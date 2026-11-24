import { neon, type NeonQueryFunction } from '@neondatabase/serverless';
import type { CacheRow, Repo, TokenRow } from './repo.js';

type Row = Record<string, unknown>;
const date = (v: unknown) => (v instanceof Date ? v : new Date(String(v)));

/** Neon Postgres over HTTP (works in serverless functions without a connection pool). */
export class PgRepo implements Repo {
  private sql: NeonQueryFunction<false, false>;

  constructor(databaseUrl: string) {
    this.sql = neon(databaseUrl);
  }

  async createInstall(id: string, secretHash: string, now: Date) {
    const inserted = await this.sql`
      INSERT INTO installs (id, secret_hash, created_at) VALUES (${id}, ${secretHash}, ${now.toISOString()})
      ON CONFLICT (id) DO NOTHING RETURNING id` as Row[];
    if (inserted.length) return 'created' as const;
    const existing = await this.getInstall(id);
    return existing?.secretHash === secretHash ? 'exists' as const : 'conflict' as const;
  }

  async getInstall(id: string) {
    const rows = await this.sql`SELECT id, secret_hash, created_at FROM installs WHERE id = ${id}` as Row[];
    const r = rows[0];
    return r ? { id: String(r.id), secretHash: String(r.secret_hash), createdAt: date(r.created_at) } : null;
  }

  async deleteInstall(id: string) {
    await this.sql`DELETE FROM installs WHERE id = ${id}`;
  }

  async saveState(state: string, installId: string, expiresAt: Date) {
    await this.sql`DELETE FROM oauth_states WHERE expires_at < now() - interval '1 hour'`;
    await this.sql`INSERT INTO oauth_states (state, install_id, expires_at) VALUES (${state}, ${installId}, ${expiresAt.toISOString()})`;
  }

  async takeState(state: string) {
    const rows = await this.sql`DELETE FROM oauth_states WHERE state = ${state} RETURNING install_id, expires_at` as Row[];
    const r = rows[0];
    return r ? { installId: String(r.install_id), expiresAt: date(r.expires_at) } : null;
  }

  async getTokens(installId: string): Promise<TokenRow | null> {
    const rows = await this.sql`
      SELECT install_id, access_enc, refresh_enc, expires_at, scope, whoop_user_id, connected_at
      FROM whoop_tokens WHERE install_id = ${installId}` as Row[];
    const r = rows[0];
    if (!r) return null;
    return {
      installId: String(r.install_id),
      accessEnc: String(r.access_enc),
      refreshEnc: String(r.refresh_enc),
      expiresAt: date(r.expires_at),
      scope: String(r.scope ?? ''),
      whoopUserId: r.whoop_user_id == null ? null : Number(r.whoop_user_id),
      connectedAt: date(r.connected_at),
    };
  }

  async saveTokens(t: TokenRow) {
    await this.sql`
      INSERT INTO whoop_tokens (install_id, access_enc, refresh_enc, expires_at, scope, whoop_user_id, connected_at, lease_until, updated_at)
      VALUES (${t.installId}, ${t.accessEnc}, ${t.refreshEnc}, ${t.expiresAt.toISOString()}, ${t.scope}, ${t.whoopUserId}, ${t.connectedAt.toISOString()}, NULL, now())
      ON CONFLICT (install_id) DO UPDATE SET
        access_enc = EXCLUDED.access_enc, refresh_enc = EXCLUDED.refresh_enc, expires_at = EXCLUDED.expires_at,
        scope = EXCLUDED.scope, whoop_user_id = COALESCE(EXCLUDED.whoop_user_id, whoop_tokens.whoop_user_id),
        connected_at = EXCLUDED.connected_at, lease_until = NULL, updated_at = now()`;
  }

  async deleteTokens(installId: string) {
    await this.sql`DELETE FROM whoop_tokens WHERE install_id = ${installId}`;
  }

  async acquireRefreshLease(installId: string, now: Date, until: Date) {
    const rows = await this.sql`
      UPDATE whoop_tokens SET lease_until = ${until.toISOString()}
      WHERE install_id = ${installId} AND (lease_until IS NULL OR lease_until <= ${now.toISOString()})
      RETURNING install_id` as Row[];
    return rows.length > 0;
  }

  async releaseRefreshLease(installId: string) {
    await this.sql`UPDATE whoop_tokens SET lease_until = NULL WHERE install_id = ${installId}`;
  }

  async getCache(installId: string, key: string): Promise<CacheRow | null> {
    const rows = await this.sql`SELECT payload, fetched_at FROM whoop_cache WHERE install_id = ${installId} AND key = ${key}` as Row[];
    const r = rows[0];
    return r ? { payload: r.payload, fetchedAt: date(r.fetched_at) } : null;
  }

  async putCache(installId: string, key: string, payload: unknown, fetchedAt: Date) {
    await this.sql`
      INSERT INTO whoop_cache (install_id, key, payload, fetched_at)
      VALUES (${installId}, ${key}, ${JSON.stringify(payload)}::jsonb, ${fetchedAt.toISOString()})
      ON CONFLICT (install_id, key) DO UPDATE SET payload = EXCLUDED.payload, fetched_at = EXCLUDED.fetched_at`;
  }

  async deleteCache(installId: string) {
    await this.sql`DELETE FROM whoop_cache WHERE install_id = ${installId}`;
  }
}
