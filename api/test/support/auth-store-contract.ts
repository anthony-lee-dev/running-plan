import { beforeEach, describe, expect, it } from "vitest";
import type { AuthStore, RateLimiter, RefreshRecord } from "../../src/ports";

const NOW = "2026-10-29T09:00:00.000Z";
const LATER = "2026-10-29T09:10:00.000Z";
const U1 = "00000000-0000-4000-8000-000000000001";
const U2 = "00000000-0000-4000-8000-000000000002";

export function refreshRecord(over: Partial<RefreshRecord> = {}): RefreshRecord {
  return {
    id: "00000000-0000-4000-8000-0000000000f1",
    userId: U1,
    familyId: "00000000-0000-4000-8000-0000000000e1",
    tokenHash: "hash-1",
    clientType: "ios",
    scopes: ["app", "activities:write"],
    createdAt: NOW,
    expiresAt: "2026-12-29T09:00:00.000Z",
    rotatedAt: null,
    revokedAt: null,
    ...over,
  };
}

/** Behaviour every AuthStore must have; run against the in-memory store and the D1 store. */
export function authStoreContract(name: string, make: () => Promise<{ store: AuthStore; reset: () => Promise<void> }>) {
  describe(`AuthStore: ${name}`, () => {
    let store: AuthStore;
    beforeEach(async () => {
      const made = await make();
      await made.reset();
      store = made.store;
    });

    it("creates a user once per email and then finds it", async () => {
      const first = await store.findOrCreateUser("a@example.com", U1, NOW);
      expect(first).toMatchObject({ created: true, user: { id: U1, email: "a@example.com" } });
      const again = await store.findOrCreateUser("a@example.com", U2, LATER);
      expect(again).toMatchObject({ created: false, user: { id: U1 } });
      expect(await store.userExists(U1)).toBe(true);
      expect(await store.userExists(U2)).toBe(false);
    });

    it("keeps one code per email, replacing the old one and resetting attempts", async () => {
      await store.saveCode("a@example.com", "h1", LATER, NOW);
      expect(await store.useCodeAttempt("a@example.com", 5)).toBe(true);
      expect(await store.useCodeAttempt("a@example.com", 5)).toBe(true);
      await store.saveCode("a@example.com", "h2", LATER, NOW);
      expect(await store.getCode("a@example.com")).toEqual({ codeHash: "h2", expiresAt: LATER, attempts: 0 });
      expect(await store.deleteCode("a@example.com")).toBe(true);
      expect(await store.deleteCode("a@example.com")).toBe(false); // single use, even when two requests race
      expect(await store.getCode("a@example.com")).toBeUndefined();
    });

    it("allows exactly the maximum number of attempts, even when they race", async () => {
      await store.saveCode("a@example.com", "h1", LATER, NOW);
      const results = await Promise.all(Array.from({ length: 12 }, () => store.useCodeAttempt("a@example.com", 5)));
      expect(results.filter(Boolean)).toHaveLength(5);
      expect(await store.useCodeAttempt("a@example.com", 5)).toBe(false);
      expect(await store.useCodeAttempt("nobody@example.com", 5)).toBe(false);
    });

    it("stores and finds a refresh token by hash", async () => {
      await store.findOrCreateUser("a@example.com", U1, NOW);
      await store.saveRefresh(refreshRecord());
      expect(await store.findRefresh("hash-1")).toEqual(refreshRecord());
      expect(await store.findRefresh("nope")).toBeUndefined();
    });

    it("rotates a refresh token only once", async () => {
      await store.findOrCreateUser("a@example.com", U1, NOW);
      await store.saveRefresh(refreshRecord());
      expect(await store.markRefreshRotated(refreshRecord().id, LATER)).toBe(true);
      expect(await store.markRefreshRotated(refreshRecord().id, LATER)).toBe(false);
      expect((await store.findRefresh("hash-1"))?.rotatedAt).toBe(LATER);
    });

    it("revokes a whole family and nothing else", async () => {
      await store.findOrCreateUser("a@example.com", U1, NOW);
      await store.saveRefresh(refreshRecord());
      await store.saveRefresh(refreshRecord({ id: "00000000-0000-4000-8000-0000000000f2", tokenHash: "hash-2" }));
      await store.saveRefresh(
        refreshRecord({ id: "00000000-0000-4000-8000-0000000000f3", tokenHash: "hash-3", familyId: "other-family" }),
      );
      await store.revokeFamily(refreshRecord().familyId, LATER);
      expect((await store.findRefresh("hash-1"))?.revokedAt).toBe(LATER);
      expect((await store.findRefresh("hash-2"))?.revokedAt).toBe(LATER);
      expect((await store.findRefresh("hash-3"))?.revokedAt).toBeNull();
      expect(await store.markRefreshRotated(refreshRecord().id, LATER)).toBe(false);
    });

    it("prunes expired codes and expired refresh tokens (rotated or revoked ones included), and nothing live", async () => {
      await store.findOrCreateUser("a@example.com", U1, NOW);
      await store.saveCode("old@example.com", "h", "2026-10-29T09:10:00.000Z", NOW);
      await store.saveCode("live@example.com", "h", "2026-10-29T10:10:00.000Z", NOW);
      const ids = (n: number) => `00000000-0000-4000-8000-0000000001a${n}`;
      await store.saveRefresh(refreshRecord({ id: ids(1), tokenHash: "expired", familyId: "dead-1", expiresAt: "2026-10-29T09:30:00.000Z" }));
      await store.saveRefresh(
        refreshRecord({ id: ids(2), tokenHash: "expired-rotated", familyId: "dead-2", expiresAt: "2026-10-29T09:30:00.000Z", rotatedAt: LATER }),
      );
      await store.saveRefresh(
        refreshRecord({ id: ids(3), tokenHash: "live-rotated", expiresAt: "2026-12-29T09:00:00.000Z", rotatedAt: LATER }),
      );
      await store.saveRefresh(refreshRecord({ id: ids(4), tokenHash: "live" }));
      // An expired rotated token whose child is still live (rotation gives the child a fresh lifetime) stays,
      // so replaying it still revokes the family.
      const fam = "00000000-0000-4000-8000-0000000000e2";
      await store.saveRefresh(
        refreshRecord({ id: ids(5), tokenHash: "parent", familyId: fam, expiresAt: "2026-10-29T09:30:00.000Z", rotatedAt: LATER }),
      );
      await store.saveRefresh(refreshRecord({ id: ids(6), tokenHash: "child", familyId: fam }));
      const result = await store.pruneExpired("2026-10-29T10:00:00.000Z");
      expect(result).toEqual({ codes: 1, refreshTokens: 2 });
      expect(await store.findRefresh("parent")).toBeDefined();
      expect(await store.getCode("old@example.com")).toBeUndefined();
      expect(await store.getCode("live@example.com")).toBeDefined();
      expect(await store.findRefresh("expired")).toBeUndefined();
      expect(await store.findRefresh("expired-rotated")).toBeUndefined();
      // A rotated token stays until it expires, so reusing it still revokes its family.
      expect(await store.findRefresh("live-rotated")).toBeDefined();
      expect(await store.findRefresh("live")).toBeDefined();
      expect(await store.pruneExpired("2026-10-29T10:00:00.000Z")).toEqual({ codes: 0, refreshTokens: 0 });
    });

    it("deleting a user removes the user and its refresh tokens", async () => {
      await store.findOrCreateUser("a@example.com", U1, NOW);
      await store.saveRefresh(refreshRecord());
      await store.deleteUser(U1);
      expect(await store.userExists(U1)).toBe(false);
      expect(await store.findRefresh("hash-1")).toBeUndefined();
    });
  });
}

/** Behaviour every RateLimiter must have. */
export function rateLimiterContract(name: string, make: () => Promise<{ limiter: RateLimiter; reset: () => Promise<void> }>) {
  describe(`RateLimiter: ${name}`, () => {
    let limiter: RateLimiter;
    beforeEach(async () => {
      const made = await make();
      await made.reset();
      limiter = made.limiter;
    });
    const at = (s: number) => new Date(Date.UTC(2026, 9, 29, 9, 0, s));

    it("allows up to the limit in a window, then says how long to wait", async () => {
      for (let i = 0; i < 3; i++) expect((await limiter.hit("k", 3, 60, at(i))).allowed).toBe(true);
      const blocked = await limiter.hit("k", 3, 60, at(10));
      expect(blocked.allowed).toBe(false);
      expect(blocked.retryAfterSec).toBeGreaterThan(0);
      expect(blocked.retryAfterSec).toBeLessThanOrEqual(60);
    });

    it("peeks at the count without counting", async () => {
      expect(await limiter.peek("p", 60, at(0))).toBe(0);
      await limiter.hit("p", 3, 60, at(1));
      await limiter.hit("p", 3, 60, at(2));
      expect(await limiter.peek("p", 60, at(3))).toBe(2);
      expect(await limiter.peek("p", 60, at(4))).toBe(2);
      expect(await limiter.peek("p", 60, at(61))).toBe(0);
    });

    it("counts keys separately and starts a new window later", async () => {
      for (let i = 0; i < 3; i++) await limiter.hit("a", 3, 60, at(i));
      expect((await limiter.hit("b", 3, 60, at(5))).allowed).toBe(true);
      expect((await limiter.hit("a", 3, 60, at(5))).allowed).toBe(false);
      expect((await limiter.hit("a", 3, 60, at(0 + 61))).allowed).toBe(true);
    });

    it("prunes windows that ended, and keeps the one still running", async () => {
      await limiter.hit("old", 3, 60, at(0));
      await limiter.hit("day", 3, 3600, at(0));
      await limiter.hit("fresh", 3, 60, at(3000));
      // Pruning at 3700s with a 3600s longest window: windows started before 100s have ended.
      expect(await limiter.prune(at(3700), 3600)).toBe(2);
      expect(await limiter.peek("fresh", 60, at(3010))).toBe(1);
      expect(await limiter.prune(at(3700), 3600)).toBe(0);
      // A pruned key starts again from one.
      expect((await limiter.hit("old", 1, 60, at(3700))).allowed).toBe(true);
    });
  });
}
