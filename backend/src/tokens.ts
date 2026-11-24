import { decrypt, encrypt } from './crypto.js';
import type { Deps } from './handlers.js';
import { WhoopError } from './whoopApi.js';

export class NotConnected extends Error {}
export class ReauthRequired extends Error {}

/** Refresh a little before WHOOP's expiry. */
const EARLY_MS = 60_000;
const LEASE_MS = 30_000;
const WAIT_MS = 250;
const WAIT_STEPS = 40;

/**
 * Returns a valid access token, refreshing it when needed.
 * WHOOP refresh tokens are single-use, so a short DB lease makes sure only one request refreshes;
 * the others wait for the new token to appear.
 */
export async function accessToken(deps: Deps, installId: string): Promise<string> {
  const key = deps.config.encKey;
  for (let step = 0; step <= WAIT_STEPS; step++) {
    const row = await deps.repo.getTokens(installId);
    if (!row) throw step === 0 ? new NotConnected() : new ReauthRequired();
    const now = deps.now();
    if (row.expiresAt.getTime() - EARLY_MS > now.getTime()) return decrypt(row.accessEnc, key);

    if (await deps.repo.acquireRefreshLease(installId, now, new Date(now.getTime() + LEASE_MS))) {
      try {
        const tokens = await deps.whoop.refresh(decrypt(row.refreshEnc, key));
        await deps.repo.saveTokens({
          ...row,
          accessEnc: encrypt(tokens.accessToken, key),
          refreshEnc: encrypt(tokens.refreshToken, key),
          expiresAt: new Date(now.getTime() + tokens.expiresIn * 1000),
          scope: tokens.scope || row.scope,
        });
        return tokens.accessToken;
      } catch (error) {
        if (error instanceof WhoopError && (error.status === 400 || error.status === 401)) {
          await deps.repo.deleteTokens(installId);
          throw new ReauthRequired();
        }
        await deps.repo.releaseRefreshLease(installId);
        throw error;
      }
    }
    await deps.sleep(WAIT_MS);
  }
  throw new Error('Timed out waiting for token refresh');
}
