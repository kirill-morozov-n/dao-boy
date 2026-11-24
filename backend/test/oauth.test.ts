import { beforeEach, describe, expect, it } from 'vitest';
import {
  handleCallback, handleConnect, handleDisconnect, handleInstallCreate, handleInstallDelete, handleStatus,
} from '../src/handlers.js';
import { AUTH, INSTALL_ID, INSTALL_SECRET, config, makeDeps, request } from './helpers.js';

async function register(deps: ReturnType<typeof makeDeps>['deps']) {
  const res = await handleInstallCreate(request('/api/v1/install', {
    method: 'POST',
    body: JSON.stringify({ installId: INSTALL_ID, secret: INSTALL_SECRET }),
    headers: { 'content-type': 'application/json' },
  }), deps);
  expect(res.status).toBe(201);
}

async function connect(env: ReturnType<typeof makeDeps>) {
  const res = await handleConnect(request('/api/v1/whoop/connect', { method: 'POST', headers: AUTH }), env.deps);
  const { url } = await res.json() as { url: string };
  const state = new URL(url).searchParams.get('state')!;
  return handleCallback(request(`/api/v1/whoop/callback?code=good-code&state=${state}`), env.deps);
}

describe('install registration', () => {
  it('stores only a hash of the secret', async () => {
    const env = makeDeps();
    await register(env.deps);
    const row = await env.repo.getInstall(INSTALL_ID);
    expect(row?.secretHash).toMatch(/^[0-9a-f]{64}$/);
    expect(JSON.stringify(row)).not.toContain(INSTALL_SECRET);
  });

  it('is idempotent for the same secret and rejects a different one', async () => {
    const env = makeDeps();
    await register(env.deps);
    const same = await handleInstallCreate(request('/api/v1/install', { method: 'POST', body: JSON.stringify({ installId: INSTALL_ID, secret: INSTALL_SECRET }) }), env.deps);
    expect(same.status).toBe(200);
    const other = await handleInstallCreate(request('/api/v1/install', { method: 'POST', body: JSON.stringify({ installId: INSTALL_ID, secret: 'b'.repeat(64) }) }), env.deps);
    expect(other.status).toBe(409);
  });

  it('validates input', async () => {
    const env = makeDeps();
    const res = await handleInstallCreate(request('/api/v1/install', { method: 'POST', body: JSON.stringify({ installId: 'nope', secret: 'short' }) }), env.deps);
    expect(res.status).toBe(400);
  });

  it('requires a valid bearer for protected routes', async () => {
    const env = makeDeps();
    await register(env.deps);
    const noAuth = await handleStatus(request('/api/v1/whoop/status'), env.deps);
    expect(noAuth.status).toBe(401);
    const wrong = await handleStatus(request('/api/v1/whoop/status', { headers: { authorization: `Bearer ${INSTALL_ID}.${'c'.repeat(64)}` } }), env.deps);
    expect(wrong.status).toBe(401);
    const ok = await handleStatus(request('/api/v1/whoop/status', { headers: AUTH }), env.deps);
    expect(ok.status).toBe(200);
  });
});

describe('WHOOP OAuth', () => {
  let env: ReturnType<typeof makeDeps>;
  beforeEach(async () => {
    env = makeDeps();
    await register(env.deps);
  });

  it('builds the authorize URL with offline scope and an 8-char state', async () => {
    const res = await handleConnect(request('/api/v1/whoop/connect', { method: 'POST', headers: AUTH }), env.deps);
    expect(res.status).toBe(200);
    const url = new URL((await res.json() as { url: string }).url);
    expect(url.origin + url.pathname).toBe('https://api.prod.whoop.com/oauth/oauth2/auth');
    expect(url.searchParams.get('client_id')).toBe(config.clientId);
    expect(url.searchParams.get('redirect_uri')).toBe(config.redirectUri);
    expect(url.searchParams.get('response_type')).toBe('code');
    const scopes = url.searchParams.get('scope')!.split(' ');
    expect(scopes).toEqual(expect.arrayContaining(['offline', 'read:cycles', 'read:recovery', 'read:sleep', 'read:workout', 'read:body_measurement']));
    expect(url.searchParams.get('state')).toMatch(/^[A-Za-z0-9]{8}$/);
  });

  it('exchanges the code, stores encrypted tokens and redirects back to the app', async () => {
    const res = await connect(env);
    expect(res.status).toBe(302);
    expect(res.headers.get('location')).toBe('trackerrings://whoop?status=ok');
    const tokens = await env.repo.getTokens(INSTALL_ID);
    expect(tokens).not.toBeNull();
    expect(tokens!.accessEnc).not.toContain('access-0');
    expect(tokens!.refreshEnc).not.toContain('refresh-0');
    expect(tokens!.expiresAt.getTime()).toBe(env.clock.now.getTime() + 3600 * 1000);
    const exchange = env.whoop.calls.find((c) => c.url.endsWith('/oauth/oauth2/token'))!;
    const form = new URLSearchParams(exchange.body);
    expect(form.get('grant_type')).toBe('authorization_code');
    expect(form.get('redirect_uri')).toBe(config.redirectUri);
  });

  it('rejects an unknown or reused state', async () => {
    const res = await handleConnect(request('/api/v1/whoop/connect', { method: 'POST', headers: AUTH }), env.deps);
    const state = new URL((await res.json() as { url: string }).url).searchParams.get('state')!;
    const first = await handleCallback(request(`/api/v1/whoop/callback?code=good-code&state=${state}`), env.deps);
    expect(first.headers.get('location')).toBe('trackerrings://whoop?status=ok');
    const reused = await handleCallback(request(`/api/v1/whoop/callback?code=good-code&state=${state}`), env.deps);
    expect(reused.headers.get('location')).toBe('trackerrings://whoop?status=error&reason=state');
  });

  it('rejects an expired state', async () => {
    const res = await handleConnect(request('/api/v1/whoop/connect', { method: 'POST', headers: AUTH }), env.deps);
    const state = new URL((await res.json() as { url: string }).url).searchParams.get('state')!;
    env.clock.now = new Date(env.clock.now.getTime() + 11 * 60 * 1000);
    const late = await handleCallback(request(`/api/v1/whoop/callback?code=good-code&state=${state}`), env.deps);
    expect(late.headers.get('location')).toBe('trackerrings://whoop?status=error&reason=state');
  });

  it('passes a user denial back to the app', async () => {
    const res = await handleCallback(request('/api/v1/whoop/callback?error=access_denied&state=abcdefgh'), env.deps);
    expect(res.headers.get('location')).toBe('trackerrings://whoop?status=error&reason=access_denied');
  });

  it('reports connection status', async () => {
    await connect(env);
    const res = await handleStatus(request('/api/v1/whoop/status', { headers: AUTH }), env.deps);
    expect(await res.json()).toMatchObject({ connected: true });
  });

  it('disconnect revokes access at WHOOP and deletes tokens and cache', async () => {
    await connect(env);
    await env.repo.putCache(INSTALL_ID, 'k', { a: 1 }, env.clock.now);
    const res = await handleDisconnect(request('/api/v1/whoop', { method: 'DELETE', headers: AUTH }), env.deps);
    expect(res.status).toBe(204);
    expect(env.whoop.calls.some((c) => c.method === 'DELETE' && c.url.endsWith('/developer/v2/user/access'))).toBe(true);
    expect(await env.repo.getTokens(INSTALL_ID)).toBeNull();
    expect(await env.repo.getCache(INSTALL_ID, 'k')).toBeNull();
  });

  it('deleting the install removes everything', async () => {
    await connect(env);
    const res = await handleInstallDelete(request('/api/v1/install', { method: 'DELETE', headers: AUTH }), env.deps);
    expect(res.status).toBe(204);
    expect(await env.repo.getInstall(INSTALL_ID)).toBeNull();
    expect(await env.repo.getTokens(INSTALL_ID)).toBeNull();
  });
});
