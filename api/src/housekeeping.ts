import type { AuthStore, RateLimiter } from "./ports";

/** The longest fixed window any caller uses (the daily summary cap). A counter older than this has ended. */
export const LONGEST_RATE_WINDOW_SEC = 24 * 60 * 60;

export interface PruneResult {
  emailCodes: number;
  refreshTokens: number;
  rateLimits: number;
}

/** Deletes expired sign-in codes, expired refresh tokens and ended rate-limit windows. Safe to run any time, any number of times. */
export async function pruneExpired(deps: { auth: AuthStore; rateLimiter: RateLimiter }, now: Date): Promise<PruneResult> {
  const expired = await deps.auth.pruneExpired(now.toISOString());
  const rateLimits = await deps.rateLimiter.prune(now, LONGEST_RATE_WINDOW_SEC);
  return { emailCodes: expired.codes, refreshTokens: expired.refreshTokens, rateLimits };
}
