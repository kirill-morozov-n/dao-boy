import type { Config } from './config.js';

export const WHOOP_AUTHORIZE_URL = 'https://api.prod.whoop.com/oauth/oauth2/auth';
export const WHOOP_TOKEN_URL = 'https://api.prod.whoop.com/oauth/oauth2/token';
export const WHOOP_API_BASE = 'https://api.prod.whoop.com/developer';
export const WHOOP_SCOPES = ['offline', 'read:recovery', 'read:cycles', 'read:workout', 'read:sleep', 'read:profile', 'read:body_measurement'];

export class WhoopError extends Error {
  constructor(public status: number, message: string) {
    super(message);
  }
}

export interface TokenSet {
  accessToken: string;
  refreshToken: string;
  expiresIn: number;
  scope: string;
}

type Fetch = typeof fetch;
const MAX_PAGES = 20;

export class WhoopApi {
  constructor(private config: Config, private fetchFn: Fetch = fetch) {}

  authorizeUrl(state: string): string {
    const url = new URL(WHOOP_AUTHORIZE_URL);
    url.searchParams.set('response_type', 'code');
    url.searchParams.set('client_id', this.config.clientId);
    url.searchParams.set('redirect_uri', this.config.redirectUri);
    url.searchParams.set('scope', WHOOP_SCOPES.join(' '));
    url.searchParams.set('state', state);
    return url.href;
  }

  exchangeCode(code: string): Promise<TokenSet> {
    return this.token({
      grant_type: 'authorization_code',
      code,
      redirect_uri: this.config.redirectUri,
      client_id: this.config.clientId,
      client_secret: this.config.clientSecret,
    });
  }

  refresh(refreshToken: string): Promise<TokenSet> {
    return this.token({
      grant_type: 'refresh_token',
      refresh_token: refreshToken,
      client_id: this.config.clientId,
      client_secret: this.config.clientSecret,
      scope: 'offline',
    });
  }

  private async token(params: Record<string, string>): Promise<TokenSet> {
    const res = await this.fetchFn(WHOOP_TOKEN_URL, {
      method: 'POST',
      headers: { 'content-type': 'application/x-www-form-urlencoded' },
      body: new URLSearchParams(params).toString(),
    });
    if (!res.ok) throw new WhoopError(res.status, `token ${params.grant_type} failed`);
    const json = await res.json() as { access_token: string; refresh_token?: string; expires_in: number; scope?: string };
    if (!json.refresh_token) throw new WhoopError(400, 'no refresh token (offline scope missing?)');
    return { accessToken: json.access_token, refreshToken: json.refresh_token, expiresIn: json.expires_in, scope: json.scope ?? '' };
  }

  async get<T>(path: string, accessToken: string, query: Record<string, string> = {}): Promise<T> {
    const url = new URL(WHOOP_API_BASE + path);
    for (const [k, v] of Object.entries(query)) url.searchParams.set(k, v);
    const res = await this.fetchFn(url.href, { headers: { authorization: `Bearer ${accessToken}` } });
    if (!res.ok) throw new WhoopError(res.status, `GET ${path} → ${res.status}`);
    return await res.json() as T;
  }

  /** Follows `next_token` pagination (25 per page). */
  async list<T>(path: string, accessToken: string, range: { start: string; end: string }): Promise<T[]> {
    const records: T[] = [];
    let nextToken: string | null | undefined;
    for (let page = 0; page < MAX_PAGES; page++) {
      const query: Record<string, string> = { limit: '25', start: range.start, end: range.end };
      if (nextToken) query.nextToken = nextToken;
      const body = await this.get<{ records: T[]; next_token?: string | null }>(path, accessToken, query);
      records.push(...body.records);
      nextToken = body.next_token;
      if (!nextToken) break;
    }
    return records;
  }

  async revoke(accessToken: string): Promise<void> {
    const res = await this.fetchFn(`${WHOOP_API_BASE}/v2/user/access`, {
      method: 'DELETE',
      headers: { authorization: `Bearer ${accessToken}` },
    });
    if (!res.ok && res.status !== 401) throw new WhoopError(res.status, 'revoke failed');
  }
}
