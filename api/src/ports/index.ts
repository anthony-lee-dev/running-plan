// Interfaces the app depends on. Adapters in src/adapters/* implement them.
import type { Profile, ProfileFields } from "../domain/profile";
import type { PlanFieldsInput, SessionContent } from "../domain/plan-input";
import type { StoredActivity } from "../domain/activities";
import type { MatchEffects, MatchRow, MatchState } from "../domain/matches";
import type { CheckInFields } from "../domain/checkins";
import type { ProposalFailure, ProposalStatus, StoredProposal } from "../domain/proposal-model";

export interface Clock {
  now(): Date;
}

export interface HealthProbe {
  /** Returns true when the storage backend answers. */
  check(): Promise<boolean>;
}

export type ClientType = "ios" | "android" | "web";
export type Scope = "app" | "activities:write";

export interface UserRecord {
  id: string;
  email: string;
  createdAt: string;
}

export interface CodeRecord {
  codeHash: string;
  expiresAt: string;
  attempts: number;
}

export interface RefreshRecord {
  id: string;
  userId: string;
  /** All tokens descended from one sign-in; revoked together when a rotated token is reused. */
  familyId: string;
  tokenHash: string;
  clientType: ClientType;
  scopes: Scope[];
  createdAt: string;
  expiresAt: string;
  rotatedAt: string | null;
  revokedAt: string | null;
}

/** Users, one-time codes and refresh tokens. Only hashes are stored, never a code or a token in clear. */
export interface AuthStore {
  /** Keeps one code per email: a new code replaces the old one and resets its attempts. */
  saveCode(email: string, codeHash: string, expiresAt: string, now: string): Promise<void>;
  getCode(email: string): Promise<CodeRecord | undefined>;
  /**
   * Takes one of the `max` attempts a code allows. Atomic, so parallel guesses cannot exceed the limit: false when
   * the attempts are used up (or there is no code).
   */
  useCodeAttempt(email: string, max: number): Promise<boolean>;
  /** True only for the caller that removed it, so a code is single use even when requests race. */
  deleteCode(email: string): Promise<boolean>;
  findOrCreateUser(email: string, newId: string, now: string): Promise<{ user: UserRecord; created: boolean }>;
  userExists(id: string): Promise<boolean>;
  saveRefresh(record: RefreshRecord): Promise<void>;
  findRefresh(tokenHash: string): Promise<RefreshRecord | undefined>;
  /** True only for the caller that rotated it; false when it was already rotated or revoked. */
  markRefreshRotated(id: string, at: string): Promise<boolean>;
  revokeFamily(familyId: string, at: string): Promise<void>;
  /** Removes the user and everything they own (account delete). */
  deleteUser(id: string): Promise<void>;
  /**
   * Housekeeping: deletes codes whose `expiresAt` is before `now`, and refresh tokens (rotated or revoked ones too) of
   * families whose every token has expired. A rotated token's child outlives it, and replaying the old one must still
   * find its family to revoke it, so an expired token stays while any token of its family is live.
   */
  pruneExpired(now: string): Promise<{ codes: number; refreshTokens: number }>;
}

/** One profile per user. Nothing is stored until the first save; until then the user has the default, revision 1. */
export interface ProfileStore {
  get(userId: string): Promise<Profile | undefined>;
  /**
   * Stores `fields` as revision `baseRevision + 1`, but only if the stored revision is `baseRevision` (1 when
   * nothing is stored). Atomic: of two racing saves against one revision, exactly one wins.
   */
  save(
    userId: string,
    baseRevision: number,
    fields: ProfileFields,
    now: string,
  ): Promise<{ ok: true; profile: Profile } | { ok: false; currentRevision: number }>;
}

/** A proposal as the export carries it: the spec's `Proposal`, already in its JSON shape. */
export interface ExportedProposal {
  id: string;
  planId: string;
  baseContentRevision: number;
  kind: "adjustment" | "interview_rerun";
  creator: { type: "rules" | "ai"; version: string };
  reason: string;
  urgent: boolean;
  changes: unknown[];
  planChanges?: unknown;
  status: "pending" | "accepted" | "dismissed" | "stale";
  createdAt: string;
  updatedAt: string;
  deletedAt: string | null;
  resolvedAt: string | null;
}

/** Everything stored for one account that is still live (tombstones left out), as flat lists. */
export interface AccountData {
  email: string;
  /** Live plans, newest start first, with weeks. */
  plans: StoredPlan[];
  /** Live sessions of the live plans, by date then id. */
  sessions: StoredSession[];
  /** Live activities, newest first. */
  activities: StoredActivity[];
  /** Matches whose session and activity are live. */
  matches: MatchRow[];
  /** Live check-ins on live sessions, by update time then id. */
  checkins: StoredCheckIn[];
  /** Live proposals of live plans, by creation time then id. */
  proposals: ExportedProposal[];
}

/**
 * The account data export (design 10): a read of every table the user owns. One call, and on D1 one batch (one
 * query against the 50-query limit), however much the account holds.
 */
export interface AccountExportStore {
  /** Undefined when the user does not exist. */
  read(userId: string): Promise<AccountData | undefined>;
}

export interface StoredPlan extends PlanFieldsInput {
  id: string;
  revision: number;
  /** Moves on any change to the plan or one of its sessions; proposals go stale when it moves. */
  contentRevision: number;
  updatedAt: string;
  deletedAt: string | null;
}

export interface StoredSession extends SessionContent {
  id: string;
  planId: string;
  revision: number;
  updatedAt: string;
  deletedAt: string | null;
}

export type CreateOutcome =
  | { status: "created" }
  /** A session id in the plan is already in use (by any user): nothing was written. */
  | { status: "conflict" }
  /** The id is taken. `mine` is false when another user holds it, which must never be revealed. */
  | { status: "exists"; mine: boolean; createHash: string | null };

export type WriteFailure = { ok: false; reason: "not_found" } | { ok: false; reason: "conflict"; currentRevision: number };

/** The plan fields a write replaces. Weeks listed here replace the plan's weeks. */
export type PlanWriteFields = Pick<StoredPlan, "goal" | "adaptive" | "weeks">;

/**
 * Plans, their weeks and sessions, all scoped to the signed-in user: another user's id is simply not found.
 * Writes compare the base revision atomically; a session write also moves the plan's contentRevision, in the
 * same transaction. Deletes are tombstones.
 */
export interface PlanStore {
  /** Idempotent on the plan id. Stores the hash of the request so a replay can be told from a different body. */
  createPlan(userId: string, plan: StoredPlan, sessions: StoredSession[], createHash: string): Promise<CreateOutcome>;
  /** The plan with its live sessions; undefined when missing, another user's, or deleted. */
  getPlan(userId: string, planId: string): Promise<{ plan: StoredPlan; sessions: StoredSession[]; createHash: string | null } | undefined>;
  /** Live plans, newest first (start date, then id), without weeks. `after` is the last plan of the previous page. */
  listPlans(userId: string, limit: number, after?: { startDate: string; id: string }): Promise<StoredPlan[]>;
  writePlan(userId: string, planId: string, baseRevision: number, fields: PlanWriteFields, now: string): Promise<{ ok: true; plan: StoredPlan } | WriteFailure>;
  deletePlan(userId: string, planId: string, baseRevision: number, now: string): Promise<{ ok: true } | WriteFailure>;

  createSession(
    userId: string,
    session: StoredSession,
    createHash: string,
  ): Promise<{ status: "created"; contentRevision: number } | { status: "exists"; mine: boolean; createHash: string | null; session?: StoredSession; contentRevision?: number } | { status: "no_plan" }>;
  /** A live session of a live plan of this user, with that plan (without weeks or sessions). */
  getSession(userId: string, sessionId: string): Promise<{ session: StoredSession; plan: StoredPlan; createHash: string | null } | undefined>;
  /** Replaces the session's content when `baseRevision` is current. */
  writeSession(userId: string, sessionId: string, baseRevision: number, next: SessionContent, now: string): Promise<{ ok: true; session: StoredSession; contentRevision: number } | WriteFailure>;
  deleteSession(userId: string, sessionId: string, baseRevision: number, now: string): Promise<{ ok: true; session: StoredSession; contentRevision: number } | WriteFailure>;
}

export interface ActivityQuery {
  from?: string;
  to?: string;
  /** Only activities still waiting for review. */
  inbox?: boolean;
  limit: number;
  /** The last activity of the previous page. */
  after?: { localDate: string; startedAt: string; id: string };
}

/** Imported activities, scoped to the user. Kept to a few queries per call: Workers Free allows 50 a request. */
export interface ActivityStore {
  /**
   * What an upload is deduped against: the user's activities whose local date is in [from, to], plus any with one of
   * these source ids whatever its date (deleted ones included, so an id is never reused).
   */
  candidates(userId: string, from: string, to: string, keys: { source: string; externalId: string }[]): Promise<StoredActivity[]>;
  /**
   * Inserts and updates in one transaction. An insert that clashes with a stored source id fails the whole import
   * (throws) rather than being dropped. Updates name ids just read for this user; another user's row is never changed.
   */
  applyImport(userId: string, creates: StoredActivity[], updates: StoredActivity[]): Promise<void>;
  get(userId: string, id: string): Promise<StoredActivity | undefined>;
  /** Newest first: local date, then start, then id, all descending. */
  list(userId: string, query: ActivityQuery): Promise<StoredActivity[]>;
  /** How many of the user's live activities are still in the inbox, whatever their date. One query. */
  countInbox(userId: string): Promise<number>;
}

/** Thrown by `MatchStore.apply` when something it read has changed since; nothing was written. */
export class MatchConflictError extends Error {
  override name = "MatchConflictError";
}

/** Matches between activities and sessions, written together with the session status and activity disposition. */
export interface MatchStore {
  /**
   * The state a match change looks at: the user's live session and activity named (when they exist), their current
   * matches, and the session or activity on the other end of those matches.
   */
  load(userId: string, ref: { sessionId?: string; activityId?: string }): Promise<MatchState>;
  /** Writes the effects in one transaction, or throws MatchConflictError if anything in `state` has changed. */
  apply(userId: string, state: MatchState, effects: MatchEffects, now: string): Promise<void>;
  /** The matches of these activities whose session is still live. */
  forActivities(userId: string, activityIds: string[]): Promise<MatchRow[]>;
  /**
   * The matches of a live plan's live sessions, each with its activity's distance and duration (left out when the
   * activity is gone). One query; the progress endpoint reads it.
   */
  forPlan(userId: string, planId: string): Promise<(MatchRow & { distanceM?: number; durationSec?: number })[]>;
  /**
   * What an upload may suggest: the user's live `planned` sessions of live plans with a date in [from, to] that have
   * no match yet. One query.
   */
  suggestionCandidates(userId: string, from: string, to: string): Promise<StoredSession[]>;
}

export interface StoredCheckIn extends CheckInFields {
  id: string;
  sessionId: string;
  revision: number;
  updatedAt: string;
  deletedAt: string | null;
}

/** Before- and after-session check-ins, on the user's live sessions. */
export interface CheckInStore {
  /** The live check-ins of one of the user's live sessions, oldest first. Empty for a session that is not theirs. */
  forSession(userId: string, sessionId: string): Promise<StoredCheckIn[]>;
  /** Idempotent on the id: an existing id is reported with the stored check-in when it is this user's. */
  create(
    userId: string,
    checkIn: StoredCheckIn,
  ): Promise<{ status: "created"; checkIn: StoredCheckIn } | { status: "exists"; mine: true; checkIn: StoredCheckIn } | { status: "exists"; mine: false } | { status: "no_session" }>;
}

/** Why a stored summary is the template: a remembered failed attempt. */
export type SummaryReason = "check_failed" | "ai_unavailable";

/** One run's stored summary. `text` is the model's paragraph, or the template for a remembered failure. */
export interface StoredSummary {
  activityId: string;
  factsHash: string;
  promptVersion: string;
  model: string;
  source: "ai" | "template";
  reason?: SummaryReason;
  text: string;
  createdAt: string;
}

/** Cached run summaries (derived data; not synced or exported). Scoped to the user: another user's activity has none. */
export interface SummaryStore {
  get(userId: string, activityId: string): Promise<StoredSummary | undefined>;
  /** Replaces the activity's summary. Nothing is written when the activity is not the user's (or is gone). */
  put(userId: string, summary: StoredSummary): Promise<void>;
}

/** Why a narrator could not answer: its allowance is used up, it failed, or it took too long. Never carries text. */
export class NarratorError extends Error {
  override name = "NarratorError";
  constructor(readonly kind: "quota" | "unavailable" | "timeout") {
    super(kind);
  }
}

/** The model behind run summaries: system and user text in, the model's raw answer out. Throws NarratorError. */
export interface RunNarrator {
  /** Recorded with a stored summary. */
  readonly model: string;
  narrate(prompt: { system: string; user: string }): Promise<unknown>;
}

/** Run summary settings that come from the deployment, not the user. */
export interface SummaryConfig {
  /** The `AI_SUMMARIES` kill switch: off means the template only and no model call. */
  aiEnabled: boolean;
  /** Model calls a day across all accounts; stays under the Workers AI free allowance. */
  dailyCallCap: number;
}

export type ProposalAccept = { ok: true; planId: string } | ProposalFailure;

/**
 * Proposals (design §6.6): what the engine suggests, kept until the user accepts or dismisses it. A pending proposal
 * becomes stale when its plan's `contentRevision` moves past `baseContentRevision`. Reads (`list`, `usedKeys`) report
 * that as soon as it happens; `markStale` writes it (moving `updatedAt`) so a sync pull can carry it. Accept and
 * dismiss check it again inside their transaction, so a proposal built on an old plan is never applied.
 */
export interface ProposalStore {
  /**
   * Stores the proposals, all for one plan. Nothing is written, and false returned, when the plan is gone or its
   * `contentRevision` is no longer the one they were built on.
   */
  create(userId: string, proposals: StoredProposal[]): Promise<boolean>;
  /** A plan's proposals with this status, newest first (at most 200). One whose plan has moved is `stale`, not `pending`. */
  list(userId: string, planId: string, status: ProposalStatus): Promise<StoredProposal[]>;
  /** The keys of the plan's adjustment proposals that still count: pending (not stale), accepted or dismissed. */
  usedKeys(userId: string, planId: string): Promise<string[]>;
  /** The plan's check-ins that are live, on live sessions: what the engine looks at. */
  checkInsForPlan(userId: string, planId: string): Promise<StoredCheckIn[]>;
  /** Marks the user's pending proposals whose plan has moved as stale. */
  markStale(userId: string, now: string): Promise<void>;
  dismiss(userId: string, proposalId: string, now: string): Promise<{ ok: true; proposal: StoredProposal } | ProposalFailure>;
  /**
   * Applies the proposal to its plan in one transaction and marks it accepted. Changes to user-owned sessions are
   * skipped unless `includeUserOwned`. A deleted session is tombstoned and its match unlinked; the plan's
   * `contentRevision` moves once (and its `revision` when plan-level changes apply).
   */
  accept(userId: string, proposalId: string, includeUserOwned: boolean, now: string): Promise<ProposalAccept>;
}

/** Where a pull stopped in one table: rows are ordered by `updatedAt`, then `id`. */
export interface SyncPosition {
  updatedAt: string;
  id: string;
}

/** A pull position per table; a table absent from it is read from the start. */
export interface SyncCursor {
  plans?: SyncPosition;
  sessions?: SyncPosition;
  checkins?: SyncPosition;
  proposals?: SyncPosition;
}

export interface SyncChanges {
  /** With their weeks. Tombstones included. */
  plans: StoredPlan[];
  sessions: StoredSession[];
  checkins: StoredCheckIn[];
  /** Tombstones included. */
  proposals: StoredProposal[];
  /** Where the next pull continues. */
  cursor: SyncCursor;
  /** A table has more rows after `cursor`. */
  hasMore: boolean;
}

/** An operation already applied, remembered under its idempotency key. */
export interface AppliedOp {
  idempotencyKey: string;
  opHash: string;
  revision: number;
}

/**
 * The offline edit queue's bookkeeping. Kept to a few queries per call: Workers Free allows 50 D1 queries a request,
 * and a batch counts as one.
 */
export interface SyncStore {
  /** The remembered operations among these keys (at most 90 per call). One query. */
  findOps(userId: string, keys: string[]): Promise<AppliedOp[]>;
  /** Remembers applied operations; a key already stored is left as it was. One batch. */
  recordOps(userId: string, ops: AppliedOp[], now: string): Promise<void>;
  /**
   * Rows changed after `cursor` (tombstones included), at most the given number per table. Five queries: plans,
   * their weeks, sessions, check-ins and proposals.
   */
  changesSince(userId: string, cursor: SyncCursor, limits: { plans: number; sessions: number; checkins: number; proposals: number }): Promise<SyncChanges>;
}

/** Sends the one-time sign-in code. Dev logs it; production sends email. */
export interface EmailSender {
  sendCode(to: string, code: string): Promise<void>;
}

export interface RateLimiter {
  /** Counts a hit in a fixed window. When over the limit, says how many seconds until the window ends. */
  hit(key: string, limit: number, windowSec: number, now: Date): Promise<{ allowed: boolean; retryAfterSec: number }>;
  /** How many hits the key has in the current window, without counting one. */
  peek(key: string, windowSec: number, now: Date): Promise<number>;
  /** Housekeeping: deletes counters whose window has ended, given the longest window any caller uses. Returns how many. */
  prune(now: Date, longestWindowSec: number): Promise<number>;
}

/** Randomness, kept behind a port so domain code and tests stay deterministic where they need to be. */
export interface IdSource {
  uuid(): string;
  /** Six decimal digits. */
  code(): string;
  /** An unguessable opaque token, URL-safe. */
  token(): string;
}

export interface AuthConfig {
  /** HS256 signing secret for access tokens. */
  jwtSecret: string;
}

export interface Deps {
  clock: Clock;
  health: HealthProbe;
  auth: AuthStore;
  profiles: ProfileStore;
  accountExport: AccountExportStore;
  plans: PlanStore;
  activities: ActivityStore;
  matches: MatchStore;
  checkIns: CheckInStore;
  summaries: SummaryStore;
  proposals: ProposalStore;
  sync: SyncStore;
  email: EmailSender;
  rateLimiter: RateLimiter;
  ids: IdSource;
  authConfig: AuthConfig;
  /** Absent means no model is wired (the Node entry): the generate endpoint answers the template with `ai_unavailable`. */
  narrator?: RunNarrator;
  summaryConfig: SummaryConfig;
}
