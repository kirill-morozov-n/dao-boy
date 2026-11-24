import type { Config } from './config.js';
import { encrypt, randomState, safeEqualHex, sha256Hex } from './crypto.js';
import { isValidTimeZone, normalize, type Summary } from './normalize.js';
import { privacyHtml } from './privacy.js';
import type { Repo } from './repo.js';
import { NotConnected, ReauthRequired, accessToken } from './tokens.js';
import { WhoopApi, WhoopError } from './whoopApi.js';

export interface Deps {
  repo: Repo;
  config: Config;
  whoop: WhoopApi;
  now(): Date;
  sleep(ms: number): Promise<void>;
}

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const SECRET = /^[A-Za-z0-9_-]{32,256}$/;
const DAY = /^\d{4}-\d{2}-\d{2}$/;
const STATE_TTL_MS = 10 * 60 * 1000;
const CACHE_TTL_MS = 10 * 60 * 1000;
const MAX_RANGE_DAYS = 62;

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' } });
const empty = (status = 204) => new Response(null, { status });
const redirect = (location: string) => new Response(null, { status: 302, headers: { location, 'cache-control': 'no-store' } });

async function authenticate(req: Request, deps: Deps): Promise<string | null> {
  const header = req.headers.get('authorization') ?? '';
  const match = /^Bearer ([^.\s]+)\.(\S+)$/.exec(header);
  if (!match) return null;
  const [, id, secret] = match;
  if (!id || !secret || !UUID.test(id)) return null;
  const install = await deps.repo.getInstall(id.toLowerCase());
  if (!install) return null;
  return safeEqualHex(install.secretHash, sha256Hex(secret)) ? install.id : null;
}

async function readJson(req: Request): Promise<Record<string, unknown> | null> {
  try {
    const value = JSON.parse(await req.text());
    return value && typeof value === 'object' ? value : null;
  } catch {
    return null;
  }
}

// POST /api/v1/install  { installId, secret }
export async function handleInstallCreate(req: Request, deps: Deps): Promise<Response> {
  const body = await readJson(req);
  const installId = typeof body?.installId === 'string' ? body.installId.toLowerCase() : '';
  const secret = typeof body?.secret === 'string' ? body.secret : '';
  if (!UUID.test(installId) || !SECRET.test(secret)) return json({ error: 'invalid_install' }, 400);
  const result = await deps.repo.createInstall(installId, sha256Hex(secret), deps.now());
  if (result === 'conflict') return json({ error: 'install_exists' }, 409);
  return json({ installId }, result === 'created' ? 201 : 200);
}

// DELETE /api/v1/install — forget everything about this install
export async function handleInstallDelete(req: Request, deps: Deps): Promise<Response> {
  const installId = await authenticate(req, deps);
  if (!installId) return json({ error: 'unauthorized' }, 401);
  await revokeQuietly(deps, installId);
  await deps.repo.deleteInstall(installId);
  return empty();
}

// POST /api/v1/whoop/connect → { url } to open in ASWebAuthenticationSession
export async function handleConnect(req: Request, deps: Deps): Promise<Response> {
  const installId = await authenticate(req, deps);
  if (!installId) return json({ error: 'unauthorized' }, 401);
  const state = randomState();
  await deps.repo.saveState(state, installId, new Date(deps.now().getTime() + STATE_TTL_MS));
  return json({ url: deps.whoop.authorizeUrl(state) });
}

// GET /api/v1/whoop/callback?code&state — WHOOP redirects here
export async function handleCallback(req: Request, deps: Deps): Promise<Response> {
  const url = new URL(req.url);
  const back = (params: Record<string, string>) => {
    const target = new URL(deps.config.appCallbackUrl);
    for (const [k, v] of Object.entries(params)) target.searchParams.set(k, v);
    return redirect(target.href);
  };
  const error = url.searchParams.get('error');
  if (error) return back({ status: 'error', reason: error.slice(0, 64) });

  const state = url.searchParams.get('state') ?? '';
  const saved = state ? await deps.repo.takeState(state) : null;
  if (!saved || saved.expiresAt.getTime() < deps.now().getTime()) return back({ status: 'error', reason: 'state' });
  const code = url.searchParams.get('code');
  if (!code) return back({ status: 'error', reason: 'code' });

  let tokens;
  try {
    tokens = await deps.whoop.exchangeCode(code);
  } catch {
    return back({ status: 'error', reason: 'exchange' });
  }
  let whoopUserId: number | null = null;
  try {
    const profile = await deps.whoop.get<{ user_id?: number }>('/v2/user/profile/basic', tokens.accessToken);
    whoopUserId = typeof profile.user_id === 'number' ? profile.user_id : null;
  } catch {
    // profile is optional
  }
  const now = deps.now();
  await deps.repo.saveTokens({
    installId: saved.installId,
    accessEnc: encrypt(tokens.accessToken, deps.config.encKey),
    refreshEnc: encrypt(tokens.refreshToken, deps.config.encKey),
    expiresAt: new Date(now.getTime() + tokens.expiresIn * 1000),
    scope: tokens.scope,
    whoopUserId,
    connectedAt: now,
  });
  await deps.repo.deleteCache(saved.installId);
  return back({ status: 'ok' });
}

// GET /api/v1/whoop/status
export async function handleStatus(req: Request, deps: Deps): Promise<Response> {
  const installId = await authenticate(req, deps);
  if (!installId) return json({ error: 'unauthorized' }, 401);
  const tokens = await deps.repo.getTokens(installId);
  return json({ connected: tokens != null, connectedAt: tokens?.connectedAt.toISOString() ?? null });
}

// DELETE /api/v1/whoop — revoke and delete tokens + cached data
export async function handleDisconnect(req: Request, deps: Deps): Promise<Response> {
  const installId = await authenticate(req, deps);
  if (!installId) return json({ error: 'unauthorized' }, 401);
  await revokeQuietly(deps, installId);
  await deps.repo.deleteTokens(installId);
  await deps.repo.deleteCache(installId);
  return empty();
}

async function revokeQuietly(deps: Deps, installId: string) {
  try {
    await deps.whoop.revoke(await accessToken(deps, installId));
  } catch {
    // not connected / already revoked — deleting locally is what matters
  }
}

// GET /api/v1/whoop/summary?from=YYYY-MM-DD&to=YYYY-MM-DD&tz=Area/City
export async function handleSummary(req: Request, deps: Deps): Promise<Response> {
  const installId = await authenticate(req, deps);
  if (!installId) return json({ error: 'unauthorized' }, 401);

  const url = new URL(req.url);
  const from = url.searchParams.get('from') ?? '';
  const to = url.searchParams.get('to') ?? '';
  const tz = url.searchParams.get('tz') ?? 'UTC';
  const fromMs = Date.parse(`${from}T00:00:00Z`);
  const toMs = Date.parse(`${to}T00:00:00Z`);
  if (!DAY.test(from) || !DAY.test(to) || Number.isNaN(fromMs) || Number.isNaN(toMs) || toMs < fromMs ||
      (toMs - fromMs) / 86_400_000 > MAX_RANGE_DAYS || !isValidTimeZone(tz)) {
    return json({ error: 'invalid_range' }, 400);
  }

  if (!(await deps.repo.getTokens(installId))) return json({ connected: false, maxHeartRate: null, days: [] } satisfies Summary);

  const key = `${from}|${to}|${tz}`;
  const cached = await deps.repo.getCache(installId, key);
  if (cached && deps.now().getTime() - cached.fetchedAt.getTime() < CACHE_TTL_MS) return json(cached.payload);

  try {
    const token = await accessToken(deps, installId);
    const range = { start: new Date(fromMs - 2 * 86_400_000).toISOString(), end: new Date(toMs + 2 * 86_400_000).toISOString() };
    const [cycles, recoveries, sleeps, workouts, body] = await Promise.all([
      deps.whoop.list('/v2/cycle', token, range),
      deps.whoop.list('/v2/recovery', token, range),
      deps.whoop.list('/v2/activity/sleep', token, range),
      deps.whoop.list('/v2/activity/workout', token, range),
      deps.whoop.get('/v2/user/measurement/body', token).catch(() => null),
    ]);
    const summary = normalize({ cycles, recoveries, sleeps, workouts, body }, { from, to, tz });
    await deps.repo.putCache(installId, key, summary, deps.now());
    return json(summary);
  } catch (error) {
    if (error instanceof NotConnected) return json({ connected: false, maxHeartRate: null, days: [] } satisfies Summary);
    if (error instanceof ReauthRequired || (error instanceof WhoopError && error.status === 401)) {
      await deps.repo.deleteTokens(installId);
      return json({ connected: false, reason: 'reauth' }, 409);
    }
    if (cached) return json({ ...(cached.payload as object), stale: true });
    return json({ error: 'whoop_unavailable' }, 503);
  }
}

export function handlePrivacy(): Response {
  return new Response(privacyHtml, { headers: { 'content-type': 'text/html; charset=utf-8' } });
}
