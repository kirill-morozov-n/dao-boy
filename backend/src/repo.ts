export interface InstallRow {
  id: string;
  secretHash: string;
  createdAt: Date;
}

export interface TokenRow {
  installId: string;
  accessEnc: string;
  refreshEnc: string;
  expiresAt: Date;
  scope: string;
  whoopUserId: number | null;
  connectedAt: Date;
}

export interface CacheRow {
  payload: unknown;
  fetchedAt: Date;
}

export interface Repo {
  /** 'created' | 'exists' (same hash) | 'conflict' (different hash) */
  createInstall(id: string, secretHash: string, now: Date): Promise<'created' | 'exists' | 'conflict'>;
  getInstall(id: string): Promise<InstallRow | null>;
  /** Removes the install and every row that belongs to it. */
  deleteInstall(id: string): Promise<void>;

  saveState(state: string, installId: string, expiresAt: Date): Promise<void>;
  /** Deletes the state and returns it (single use). */
  takeState(state: string): Promise<{ installId: string; expiresAt: Date } | null>;

  getTokens(installId: string): Promise<TokenRow | null>;
  /** Upsert; also releases a refresh lease. */
  saveTokens(row: TokenRow): Promise<void>;
  deleteTokens(installId: string): Promise<void>;
  /** Short lease so that only one request refreshes a (single-use) refresh token. */
  acquireRefreshLease(installId: string, now: Date, until: Date): Promise<boolean>;
  releaseRefreshLease(installId: string): Promise<void>;

  getCache(installId: string, key: string): Promise<CacheRow | null>;
  putCache(installId: string, key: string, payload: unknown, fetchedAt: Date): Promise<void>;
  deleteCache(installId: string): Promise<void>;
}

/** In-memory implementation (tests, local dev). */
export class MemoryRepo implements Repo {
  private installs = new Map<string, InstallRow>();
  private states = new Map<string, { installId: string; expiresAt: Date }>();
  private tokens = new Map<string, TokenRow>();
  private leases = new Map<string, Date>();
  private cache = new Map<string, CacheRow>();

  async createInstall(id: string, secretHash: string, now: Date) {
    const existing = this.installs.get(id);
    if (existing) return existing.secretHash === secretHash ? 'exists' : 'conflict';
    this.installs.set(id, { id, secretHash, createdAt: now });
    return 'created';
  }
  async getInstall(id: string) { return this.installs.get(id) ?? null; }
  async deleteInstall(id: string) {
    this.installs.delete(id);
    this.tokens.delete(id);
    this.leases.delete(id);
    for (const [k, v] of this.states) if (v.installId === id) this.states.delete(k);
    await this.deleteCache(id);
  }

  async saveState(state: string, installId: string, expiresAt: Date) { this.states.set(state, { installId, expiresAt }); }
  async takeState(state: string) {
    const row = this.states.get(state) ?? null;
    this.states.delete(state);
    return row;
  }

  async getTokens(installId: string) { return this.tokens.get(installId) ?? null; }
  async saveTokens(row: TokenRow) {
    this.tokens.set(row.installId, { ...row });
    this.leases.delete(row.installId);
  }
  async deleteTokens(installId: string) {
    this.tokens.delete(installId);
    this.leases.delete(installId);
  }
  async acquireRefreshLease(installId: string, now: Date, until: Date) {
    const current = this.leases.get(installId);
    if (current && current > now) return false;
    this.leases.set(installId, until);
    return true;
  }
  async releaseRefreshLease(installId: string) { this.leases.delete(installId); }

  async getCache(installId: string, key: string) { return this.cache.get(`${installId}|${key}`) ?? null; }
  async putCache(installId: string, key: string, payload: unknown, fetchedAt: Date) {
    this.cache.set(`${installId}|${key}`, { payload, fetchedAt });
  }
  async deleteCache(installId: string) {
    for (const k of this.cache.keys()) if (k.startsWith(`${installId}|`)) this.cache.delete(k);
  }
}
