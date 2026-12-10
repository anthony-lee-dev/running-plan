import { env } from "cloudflare:workers";
import { applyD1Migrations } from "cloudflare:test";
import { beforeAll, describe, expect, it } from "vitest";
import worker, { type Env } from "../../../src/index";

const ctx = { waitUntil() {}, passThroughOnException() {} } as unknown as ExecutionContext;
const fakeEmail = { send: async () => ({}) };
const SECRET = "worker-test-secret-worker-test-secret";

beforeAll(async () => {
  await applyD1Migrations(env.DB, env.TEST_MIGRATIONS);
});

const call = (overrides: Partial<Env>, path = "/v1/auth/email/start", body: unknown = { email: "runner@example.com" }) =>
  worker.fetch(
    new Request(`http://localhost${path}`, { method: "POST", body: JSON.stringify(body), headers: { "content-type": "application/json" } }),
    { DB: env.DB, ...overrides },
    ctx,
  );

describe("Workers entry configuration", () => {
  it("refuses to run without a signing secret, or with a short one", async () => {
    for (const JWT_SECRET of [undefined, "", "too-short"]) {
      const res = await call({ JWT_SECRET, EMAIL: fakeEmail, MAIL_FROM: "a@example.com" });
      expect(res.status).toBe(500);
      expect((await res.json()) as { type: string }).toMatchObject({ type: "misconfigured" });
    }
  });

  it("refuses to run without email configured, so codes are never logged by accident", async () => {
    expect((await call({ JWT_SECRET: SECRET })).status).toBe(500);
    expect((await call({ JWT_SECRET: SECRET, EMAIL: fakeEmail })).status).toBe(500);
    expect((await call({ JWT_SECRET: SECRET, ALLOW_LOG_EMAIL: "yes" })).status).toBe(500);
  });

  it("runs with the explicit local-dev opt-in, which only logs the code", async () => {
    const res = await call({ JWT_SECRET: SECRET, ALLOW_LOG_EMAIL: "1" });
    expect(res.status).toBe(202);
  });

  it("serves the health check once configured", async () => {
    const res = await worker.fetch(new Request("http://localhost/v1/health"), { DB: env.DB, JWT_SECRET: SECRET, ALLOW_LOG_EMAIL: "1" }, ctx);
    expect(res.status).toBe(200);
  });

  it("prunes expired rows from D1 on the cron trigger, without needing any secret", async () => {
    const waits: Promise<unknown>[] = [];
    const sctx = { waitUntil: (p: Promise<unknown>) => void waits.push(p), passThroughOnException() {} } as unknown as ExecutionContext;
    await env.DB.batch([
      env.DB.prepare("DELETE FROM email_codes"),
      env.DB.prepare("INSERT INTO email_codes (email, code_hash, expires_at, attempts, created_at) VALUES ('old@example.com', 'h', '2026-12-01T00:10:00.000Z', 0, '2026-12-01T00:00:00.000Z')"),
      env.DB.prepare("INSERT INTO email_codes (email, code_hash, expires_at, attempts, created_at) VALUES ('live@example.com', 'h', '2026-12-09T00:10:00.000Z', 0, '2026-12-01T00:00:00.000Z')"),
      env.DB.prepare("INSERT OR REPLACE INTO rate_limits (key, window_start, count) VALUES ('old', 1000, 3)"),
    ]);
    const controller = { scheduledTime: Date.parse("2026-12-05T03:17:00.000Z"), cron: "17 3 * * *", noRetry() {} } as ScheduledController;
    await worker.scheduled!(controller, { DB: env.DB }, sctx);
    await Promise.all(waits);
    const left = await env.DB.prepare("SELECT email FROM email_codes").all<{ email: string }>();
    expect(left.results.map((r) => r.email)).toEqual(["live@example.com"]);
    expect((await env.DB.prepare("SELECT COUNT(*) AS n FROM rate_limits WHERE key = 'old'").first<{ n: number }>())?.n).toBe(0);
  });
});
