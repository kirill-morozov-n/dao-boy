import { MemoryRepo } from '../src/repo.js';
import { WhoopApi } from '../src/whoopApi.js';
import type { Config } from '../src/config.js';
import type { Deps } from '../src/handlers.js';

export const config: Config = {
  clientId: 'client-123',
  clientSecret: 'secret-xyz',
  redirectUri: 'https://rings.example/api/v1/whoop/callback',
  encKey: Buffer.alloc(32, 7).toString('base64'),
  appCallbackUrl: 'trackerrings://whoop',
  databaseUrl: '',
};

export interface FakeWhoop {
  fetch: typeof fetch;
  calls: { method: string; url: string; body?: string; auth?: string | null }[];
  /** Current valid refresh token (rotates on every refresh). */
  refreshToken: string;
  accessToken: string;
  refreshDelayMs: number;
  rateLimited: boolean;
  data: {
    cycles: unknown[];
    recoveries: unknown[];
    sleeps: unknown[];
    workouts: unknown[];
    body: unknown;
  };
}

export function fakeWhoop(): FakeWhoop {
  let generation = 0;
  const fake: FakeWhoop = {
    calls: [],
    refreshToken: 'refresh-0',
    accessToken: 'access-0',
    refreshDelayMs: 0,
    rateLimited: false,
    data: { cycles: [], recoveries: [], sleeps: [], workouts: [], body: { max_heart_rate: 192 } },
    fetch: async (input: RequestInfo | URL, init?: RequestInit) => {
      const url = new URL(typeof input === 'string' ? input : input instanceof URL ? input.href : input.url);
      const method = init?.method ?? 'GET';
      const body = typeof init?.body === 'string' ? init.body : init?.body ? String(init.body) : undefined;
      const headers = new Headers(init?.headers);
      fake.calls.push({ method, url: url.href, body, auth: headers.get('authorization') });

      if (url.pathname === '/oauth/oauth2/token') {
        const form = new URLSearchParams(body);
        if (form.get('client_secret') !== config.clientSecret) return json({ error: 'invalid_client' }, 401);
        if (form.get('grant_type') === 'authorization_code') {
          if (form.get('code') !== 'good-code') return json({ error: 'invalid_grant' }, 400);
          return json(tokenResponse(fake));
        }
        if (form.get('grant_type') === 'refresh_token') {
          if (fake.refreshDelayMs) await new Promise((r) => setTimeout(r, fake.refreshDelayMs));
          if (form.get('refresh_token') !== fake.refreshToken) return json({ error: 'invalid_grant' }, 400);
          generation += 1;
          fake.refreshToken = `refresh-${generation}`;
          fake.accessToken = `access-${generation}`;
          return json(tokenResponse(fake));
        }
      }

      if (fake.rateLimited) return json({ error: 'rate' }, 429);
      if (headers.get('authorization') !== `Bearer ${fake.accessToken}`) return json({ error: 'unauthorized' }, 401);

      const page = (records: unknown[]) => {
        // two records per page to exercise pagination
        const offset = Number(url.searchParams.get('nextToken') ?? 0);
        const slice = records.slice(offset, offset + 2);
        const next = offset + 2 < records.length ? String(offset + 2) : null;
        return json({ records: slice, next_token: next });
      };
      switch (url.pathname) {
        case '/developer/v2/cycle': return page(fake.data.cycles);
        case '/developer/v2/recovery': return page(fake.data.recoveries);
        case '/developer/v2/activity/sleep': return page(fake.data.sleeps);
        case '/developer/v2/activity/workout': return page(fake.data.workouts);
        case '/developer/v2/user/measurement/body': return json(fake.data.body);
        case '/developer/v2/user/profile/basic': return json({ user_id: 10129, email: 'x@example.com', first_name: 'A', last_name: 'B' });
        case '/developer/v2/user/access': return new Response(null, { status: 204 });
      }
      return json({ error: 'not found' }, 404);
    },
  };
  return fake;
}

function tokenResponse(fake: FakeWhoop) {
  return { access_token: fake.accessToken, refresh_token: fake.refreshToken, expires_in: 3600, scope: 'offline read:cycles', token_type: 'bearer' };
}

function json(value: unknown, status = 200): Response {
  return new Response(JSON.stringify(value), { status, headers: { 'content-type': 'application/json' } });
}

export function makeDeps(now = new Date('2026-11-12T12:00:00Z')) {
  const whoop = fakeWhoop();
  const repo = new MemoryRepo();
  const clock = { now };
  const deps: Deps = {
    repo,
    config,
    whoop: new WhoopApi(config, whoop.fetch),
    now: () => clock.now,
    sleep: async () => {},
  };
  return { deps, repo, whoop, clock };
}

export const INSTALL_ID = '6f1c1f0e-8a7b-4b8e-9a51-2a0d2b7f0c11';
export const INSTALL_SECRET = 'a'.repeat(64);
export const AUTH = { authorization: `Bearer ${INSTALL_ID}.${INSTALL_SECRET}` };

export function request(path: string, init: RequestInit = {}): Request {
  return new Request(`https://rings.example${path}`, init);
}
