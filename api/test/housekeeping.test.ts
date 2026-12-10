import { describe, expect, it } from "vitest";
import { pruneExpired } from "../src/housekeeping";
import { MemoryAuthStore, MemoryRateLimiter } from "../src/adapters/memory";

describe("pruneExpired", () => {
  it("clears expired codes and tokens and ended windows, and reports the counts", async () => {
    const auth = new MemoryAuthStore();
    const rateLimiter = new MemoryRateLimiter();
    const t0 = new Date("2026-12-01T00:00:00.000Z");
    await auth.saveCode("old@example.com", "h", "2026-12-01T00:10:00.000Z");
    await auth.saveCode("live@example.com", "h", "2026-12-03T00:10:00.000Z");
    await rateLimiter.hit("verify:ip:1", 5, 3600, t0);
    await rateLimiter.hit("summary:global:day", 600, 86_400, new Date("2026-12-02T12:00:00.000Z"));
    const result = await pruneExpired({ auth, rateLimiter }, new Date("2026-12-02T18:00:00.000Z"));
    expect(result).toEqual({ emailCodes: 1, refreshTokens: 0, rateLimits: 1 });
    expect(await auth.getCode("live@example.com")).toBeDefined();
    expect(await rateLimiter.peek("summary:global:day", 86_400, new Date("2026-12-02T12:00:00.000Z"))).toBe(1);
  });
});
