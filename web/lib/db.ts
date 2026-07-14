// SQLite via Node's built-in node:sqlite — no native dependencies, no
// services. The database file lives in web/data/ (gitignored). Columns are
// added via lightweight migrations so a v0.2 dev database upgrades in place.
//
// Privacy by construction: there are no columns for code, prompts, outputs,
// file paths, or repo names. Nothing forbidden has anywhere to land.
import { DatabaseSync } from "node:sqlite";
import { mkdirSync } from "node:fs";
import path from "node:path";
import crypto from "node:crypto";
// personality.ts only type-imports from this file, so this is not a runtime cycle.
import { BADGE_DEFS, BADGE_BY_KEY, computeRatings, type BadgeContext as PersonalityBadgeContext } from "./personality";

export interface User {
  id: number;
  username: string;
  display_name: string | null;
  bio: string | null;
  visibility: string; // public | friends | private
  avatar_ext: string | null; // uploaded avatar extension; null = deterministic default
  email: string | null; // optional sign-in alias; never shown publicly
  token: string;
  password_hash: string | null; // null for pre-v0.4 dev accounts (token sign-in)
  plan: string; // legacy placeholder; real plan state lives in user_entitlements
  show_ratings: number; // personality visibility flags (1 = shown to allowed viewers)
  show_badges: number;
  show_usage: number; // usage/cost cards public — off by default
  show_breakdown: number; // tool/model breakdown public
  on_leaderboards: number;
  on_chaos_boards: number;
  created_at: string;
  last_active_at: string | null;
}

export interface IncomingEvent {
  event_id: string;
  source: string;
  event_name: string;
  event_type: string;
  occurred_at: string;
  model_name?: string | null;
  project_alias?: string | null;
  idle_category?: string | null;
  idle_seconds?: number | null;
  duration_seconds?: number | null;
}

export interface ProfileStats {
  user_id: number;
  username: string;
  display_name: string | null;
  avatar_ext: string | null;
  bio: string | null;
  visibility: string;
  created_at: string;
  tickets_completed: number;
  victory_noise_seconds: number;
  loops_finished: number;
  permission_idle_seconds: number;
  post_ticket_idle_seconds: number;
  permission_prompts: number;
  avg_permission_response_seconds: number | null;
  current_streak_days: number;
  last_active_at: string | null;
  favorite_tool: string | null;
  top_model: string | null;
  source_counts: Record<string, number>;
  night_completions: number; // completions in the "late night" UTC window
  badge_count: number;
}

export const KNOWN_SOURCES = ["claude", "codex", "gemini", "grok", "manual", "unknown"];
export const KNOWN_EVENT_TYPES = [
  "completion",
  "permission_wait_start",
  "permission_wait_end",
  "work_start",
  "work_end",
  "playback_start",
  "playback_stop",
];
export const KNOWN_IDLE_CATEGORIES = ["permission_idle", "post_ticket_idle"];
export const VISIBILITIES = ["public", "friends", "private"];

const globalStore = globalThis as unknown as { __loopaDB?: DatabaseSync };

export function db(): DatabaseSync {
  if (globalStore.__loopaDB) return globalStore.__loopaDB;
  const dir = path.join(process.cwd(), "data");
  mkdirSync(dir, { recursive: true });
  const handle = new DatabaseSync(path.join(dir, "loopa.db"));
  handle.exec(`
    PRAGMA journal_mode = WAL;
    CREATE TABLE IF NOT EXISTS users (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      username TEXT UNIQUE NOT NULL,
      display_name TEXT,
      token TEXT UNIQUE NOT NULL,
      created_at TEXT NOT NULL,
      last_active_at TEXT
    );
    CREATE TABLE IF NOT EXISTS events (
      id TEXT PRIMARY KEY,
      user_id INTEGER NOT NULL REFERENCES users(id),
      source TEXT NOT NULL,
      event_name TEXT NOT NULL,
      occurred_at TEXT NOT NULL,
      project_alias TEXT,
      created_at TEXT NOT NULL
    );
    CREATE INDEX IF NOT EXISTS idx_events_user ON events(user_id, occurred_at);
    CREATE TABLE IF NOT EXISTS user_stats (
      user_id INTEGER PRIMARY KEY REFERENCES users(id),
      victory_noise_seconds INTEGER NOT NULL DEFAULT 0,
      loops_finished INTEGER NOT NULL DEFAULT 0,
      updated_at TEXT
    );
    CREATE TABLE IF NOT EXISTS friendships (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      requester_id INTEGER NOT NULL REFERENCES users(id),
      recipient_id INTEGER NOT NULL REFERENCES users(id),
      status TEXT NOT NULL DEFAULT 'pending',
      created_at TEXT NOT NULL,
      UNIQUE(requester_id, recipient_id)
    );
    CREATE TABLE IF NOT EXISTS clubs (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      slug TEXT UNIQUE NOT NULL,
      name TEXT NOT NULL,
      description TEXT,
      visibility TEXT NOT NULL DEFAULT 'private',
      created_by_user_id INTEGER NOT NULL REFERENCES users(id),
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS club_members (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      club_id INTEGER NOT NULL REFERENCES clubs(id) ON DELETE CASCADE,
      user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      role TEXT NOT NULL CHECK(role IN ('owner', 'admin', 'member')),
      joined_at TEXT NOT NULL,
      invited_by_user_id INTEGER REFERENCES users(id),
      UNIQUE(club_id, user_id)
    );
    CREATE TABLE IF NOT EXISTS club_invites (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      club_id INTEGER NOT NULL REFERENCES clubs(id) ON DELETE CASCADE,
      token_hash TEXT UNIQUE NOT NULL,
      created_by_user_id INTEGER NOT NULL REFERENCES users(id),
      created_at TEXT NOT NULL,
      expires_at TEXT,
      max_uses INTEGER,
      use_count INTEGER NOT NULL DEFAULT 0,
      revoked_at TEXT
    );
    CREATE TABLE IF NOT EXISTS user_entitlements (
      user_id INTEGER PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
      current_plan TEXT NOT NULL DEFAULT 'free' CHECK(current_plan IN ('free', 'plus_trial', 'plus')),
      trial_started_at TEXT,
      trial_ends_at TEXT,
      trial_consumed_at TEXT,
      plus_started_at TEXT,
      plus_ends_at TEXT,
      updated_at TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS club_entitlements (
      club_id INTEGER PRIMARY KEY REFERENCES clubs(id) ON DELETE CASCADE,
      current_plan TEXT NOT NULL DEFAULT 'free' CHECK(current_plan IN ('free', 'club_plus_trial', 'club_plus')),
      trial_started_at TEXT,
      trial_ends_at TEXT,
      trial_consumed_at TEXT,
      club_plus_started_at TEXT,
      club_plus_ends_at TEXT,
      updated_at TEXT NOT NULL
    );
    CREATE TABLE IF NOT EXISTS upgrade_prompt_events (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
      prompt_id TEXT NOT NULL,
      seen_at TEXT NOT NULL,
      dismissed_at TEXT,
      converted_at TEXT,
      UNIQUE(user_id, prompt_id)
    );
    CREATE TABLE IF NOT EXISTS user_appearance (
      user_id INTEGER PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
      mode TEXT NOT NULL,
      theme_preset TEXT NOT NULL,
      accent TEXT NOT NULL,
      motion TEXT NOT NULL,
      background TEXT NOT NULL,
      updated_at TEXT NOT NULL
    );
    CREATE INDEX IF NOT EXISTS idx_club_members_club ON club_members(club_id);
    CREATE INDEX IF NOT EXISTS idx_club_members_user ON club_members(user_id);
    CREATE UNIQUE INDEX IF NOT EXISTS idx_club_members_club_user ON club_members(club_id, user_id);
    CREATE INDEX IF NOT EXISTS idx_club_invites_club ON club_invites(club_id);
    CREATE UNIQUE INDEX IF NOT EXISTS idx_club_invites_hash ON club_invites(token_hash);
    CREATE INDEX IF NOT EXISTS idx_upgrade_prompt_user ON upgrade_prompt_events(user_id, prompt_id);
  `);
  handle.exec(`
    CREATE TABLE IF NOT EXISTS badges (
      id INTEGER PRIMARY KEY AUTOINCREMENT,
      user_id INTEGER NOT NULL REFERENCES users(id),
      badge_key TEXT NOT NULL,
      awarded_at TEXT NOT NULL,
      metadata TEXT,
      UNIQUE(user_id, badge_key)
    );
  `);
  // v0.3 migrations (no-ops on fresh databases).
  ensureColumn(handle, "users", "bio", "bio TEXT");
  ensureColumn(handle, "users", "visibility", "visibility TEXT NOT NULL DEFAULT 'public'");
  // v0.5: avatar + query indexes for leaderboard/profile/activity paths.
  ensureColumn(handle, "users", "avatar_ext", "avatar_ext TEXT");
  // v0.6: optional email (sign-in alias; never required, never public).
  ensureColumn(handle, "users", "email", "email TEXT");
  // Event indexes below depend on columns added by the v0.4 migration. Run
  // these additions first so a genuinely fresh database can initialize too.
  ensureColumn(handle, "events", "event_type", "event_type TEXT NOT NULL DEFAULT 'completion'");
  ensureColumn(handle, "events", "model_name", "model_name TEXT");
  ensureColumn(handle, "events", "idle_category", "idle_category TEXT");
  ensureColumn(handle, "events", "idle_seconds", "idle_seconds INTEGER");
  ensureColumn(handle, "events", "duration_seconds", "duration_seconds INTEGER");
  handle.exec(`
    CREATE INDEX IF NOT EXISTS idx_events_user_type ON events(user_id, event_type, occurred_at);
    CREATE INDEX IF NOT EXISTS idx_events_type_time_user ON events(event_type, occurred_at, user_id);
    CREATE INDEX IF NOT EXISTS idx_events_source_type_time_user ON events(source, event_type, occurred_at, user_id);
    CREATE INDEX IF NOT EXISTS idx_badges_user ON badges(user_id, awarded_at);
    CREATE INDEX IF NOT EXISTS idx_friendships_recipient ON friendships(recipient_id, status);
    CREATE INDEX IF NOT EXISTS idx_friendships_requester ON friendships(requester_id, status);
  `);
  // v0.4 migrations: auth + personality/privacy flags.
  ensureColumn(handle, "users", "password_hash", "password_hash TEXT");
  ensureColumn(handle, "users", "plan", "plan TEXT NOT NULL DEFAULT 'full'");
  ensureColumn(handle, "users", "show_ratings", "show_ratings INTEGER NOT NULL DEFAULT 1");
  ensureColumn(handle, "users", "show_badges", "show_badges INTEGER NOT NULL DEFAULT 1");
  ensureColumn(handle, "users", "show_usage", "show_usage INTEGER NOT NULL DEFAULT 0");
  ensureColumn(handle, "users", "show_breakdown", "show_breakdown INTEGER NOT NULL DEFAULT 1");
  ensureColumn(handle, "users", "on_leaderboards", "on_leaderboards INTEGER NOT NULL DEFAULT 1");
  ensureColumn(handle, "users", "on_chaos_boards", "on_chaos_boards INTEGER NOT NULL DEFAULT 1");
  ensureColumn(handle, "user_stats", "permission_idle_seconds", "permission_idle_seconds INTEGER NOT NULL DEFAULT 0");
  ensureColumn(handle, "user_stats", "post_ticket_idle_seconds", "post_ticket_idle_seconds INTEGER NOT NULL DEFAULT 0");
  ensureColumn(handle, "user_stats", "permission_prompts", "permission_prompts INTEGER NOT NULL DEFAULT 0");
  globalStore.__loopaDB = handle;
  return handle;
}

function ensureColumn(handle: DatabaseSync, table: string, column: string, ddl: string) {
  const cols = handle.prepare(`PRAGMA table_info(${table})`).all() as unknown as { name: string }[];
  if (!cols.some((c) => c.name === column)) {
    handle.exec(`ALTER TABLE ${table} ADD COLUMN ${ddl}`);
  }
}

// MARK: users

export function createUser(
  username: string,
  displayName: string | null,
  bio: string | null,
  passwordHash: string,
  email: string | null = null
): User | null {
  if (userByUsername(username)) return null;
  if (email && userByEmail(email)) return null;
  const token = crypto.randomBytes(24).toString("hex");
  const now = new Date().toISOString();
  db()
    .prepare("INSERT INTO users (username, display_name, bio, token, password_hash, email, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)")
    .run(username, displayName, bio, token, passwordHash, email, now);
  return userByUsername(username);
}

export function userByEmail(email: string): User | null {
  if (!email) return null;
  return (db().prepare("SELECT * FROM users WHERE email = ?").get(email.toLowerCase()) as unknown as User | undefined) ?? null;
}

export function setPasswordHash(userId: number, passwordHash: string) {
  db().prepare("UPDATE users SET password_hash = ? WHERE id = ?").run(passwordHash, userId);
}

export const FLAG_KEYS = [
  "show_ratings", "show_badges", "show_usage", "show_breakdown", "on_leaderboards", "on_chaos_boards",
] as const;
export type FlagKey = (typeof FLAG_KEYS)[number];

export function updateFlags(userId: number, flags: Partial<Record<FlagKey, boolean>>) {
  for (const key of FLAG_KEYS) {
    const value = flags[key];
    if (value === undefined) continue;
    db().prepare(`UPDATE users SET ${key} = ? WHERE id = ?`).run(value ? 1 : 0, userId);
  }
}

export function userByUsername(username: string): User | null {
  return (db().prepare("SELECT * FROM users WHERE username = ?").get(username) as unknown as User | undefined) ?? null;
}

export function userByToken(token: string): User | null {
  if (!token) return null;
  return (db().prepare("SELECT * FROM users WHERE token = ?").get(token) as unknown as User | undefined) ?? null;
}

export function updateProfile(userId: number, fields: { display_name?: string | null; bio?: string | null; visibility?: string }) {
  const user = db().prepare("SELECT * FROM users WHERE id = ?").get(userId) as unknown as User;
  const displayName = fields.display_name !== undefined ? fields.display_name : user.display_name;
  const bio = fields.bio !== undefined ? fields.bio : user.bio;
  const visibility = fields.visibility && VISIBILITIES.includes(fields.visibility) ? fields.visibility : user.visibility;
  db()
    .prepare("UPDATE users SET display_name = ?, bio = ?, visibility = ? WHERE id = ?")
    .run(displayName, bio, visibility, userId);
}

export function regenerateToken(userId: number): string {
  const token = crypto.randomBytes(24).toString("hex");
  db().prepare("UPDATE users SET token = ? WHERE id = ?").run(token, userId);
  return token;
}

// MARK: friendships

export interface FriendRequest {
  id: number;
  requester: User;
  created_at: string;
}

export function friendshipBetween(a: number, b: number): { id: number; status: string; requester_id: number } | null {
  const row = db()
    .prepare(
      "SELECT id, status, requester_id FROM friendships WHERE (requester_id = ? AND recipient_id = ?) OR (requester_id = ? AND recipient_id = ?)"
    )
    .get(a, b, b, a) as unknown as { id: number; status: string; requester_id: number } | undefined;
  return row ?? null;
}

export function sendFriendRequest(fromId: number, toUsername: string): string {
  const to = userByUsername(toUsername);
  if (!to) return "No such user.";
  if (to.id === fromId) return "That's you. Friendship with yourself is assumed.";
  const existing = friendshipBetween(fromId, to.id);
  if (existing) {
    if (existing.status === "accepted") return "Already friends.";
    if (existing.requester_id === fromId) return "Request already sent.";
    // They asked first — accept instead.
    db().prepare("UPDATE friendships SET status = 'accepted' WHERE id = ?").run(existing.id);
    return "They'd already asked — you're friends now.";
  }
  db()
    .prepare("INSERT INTO friendships (requester_id, recipient_id, status, created_at) VALUES (?, ?, 'pending', ?)")
    .run(fromId, to.id, new Date().toISOString());
  return "Request sent.";
}

export function respondFriendRequest(id: number, userId: number, accept: boolean): string {
  const row = db().prepare("SELECT * FROM friendships WHERE id = ? AND recipient_id = ? AND status = 'pending'").get(id, userId) as
    | { id: number }
    | undefined;
  if (!row) return "No such pending request.";
  if (accept) {
    db().prepare("UPDATE friendships SET status = 'accepted' WHERE id = ?").run(id);
    return "Accepted.";
  }
  db().prepare("DELETE FROM friendships WHERE id = ?").run(id);
  return "Declined.";
}

export function removeFriend(userId: number, otherUsername: string): string {
  const other = userByUsername(otherUsername);
  if (!other) return "No such user.";
  const existing = friendshipBetween(userId, other.id);
  if (!existing) return "You weren't friends.";
  db().prepare("DELETE FROM friendships WHERE id = ?").run(existing.id);
  return "Removed.";
}

export function friendsOf(userId: number): User[] {
  return db()
    .prepare(
      `SELECT u.* FROM friendships f
       JOIN users u ON u.id = CASE WHEN f.requester_id = ? THEN f.recipient_id ELSE f.requester_id END
       WHERE (f.requester_id = ? OR f.recipient_id = ?) AND f.status = 'accepted'`
    )
    .all(userId, userId, userId) as unknown as User[];
}

export function pendingRequestsFor(userId: number): FriendRequest[] {
  const rows = db()
    .prepare("SELECT f.id, f.created_at, f.requester_id FROM friendships f WHERE f.recipient_id = ? AND f.status = 'pending'")
    .all(userId) as unknown as { id: number; created_at: string; requester_id: number }[];
  return rows.map((r) => ({
    id: r.id,
    created_at: r.created_at,
    requester: db().prepare("SELECT * FROM users WHERE id = ?").get(r.requester_id) as unknown as User,
  }));
}

export function areFriends(a: number, b: number): boolean {
  return friendshipBetween(a, b)?.status === "accepted";
}

/// Can `viewer` (nullable) see `target`'s stats/activity?
export function canView(target: User, viewer: User | null): boolean {
  if (viewer && viewer.id === target.id) return true;
  switch (target.visibility) {
    case "public":
      return true;
    case "friends":
      return viewer != null && areFriends(viewer.id, target.id);
    default:
      return false;
  }
}

// MARK: events (idempotent on event id)

export function recordEvents(userId: number, events: IncomingEvent[]): { accepted: number; duplicates: number } {
  const insert = db().prepare(
    `INSERT OR IGNORE INTO events
     (id, user_id, source, event_name, event_type, occurred_at, model_name, project_alias, idle_category, idle_seconds, duration_seconds, created_at)
     VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`
  );
  const now = new Date().toISOString();
  let accepted = 0;
  for (const e of events) {
    const result = insert.run(
      e.event_id, userId, e.source, e.event_name, e.event_type, e.occurred_at,
      e.model_name ?? null, e.project_alias ?? null, e.idle_category ?? null,
      e.idle_seconds ?? null, e.duration_seconds ?? null, now
    );
    if (Number(result.changes) > 0) accepted += 1;
  }
  db().prepare("UPDATE users SET last_active_at = ? WHERE id = ?").run(now, userId);
  return { accepted, duplicates: events.length - accepted };
}

// Lifetime counters are absolute values from the app; MAX-merge keeps
// re-sending idempotent (a duplicate sync can never inflate anything).
export function mergeStats(
  userId: number,
  stats: { victory_noise_seconds?: number; loops_finished?: number; permission_idle_seconds?: number; post_ticket_idle_seconds?: number; permission_prompts?: number }
) {
  const clean = (v: unknown) => (Number.isFinite(Number(v)) ? Math.max(0, Number(v)) : 0);
  db()
    .prepare(
      `INSERT INTO user_stats (user_id, victory_noise_seconds, loops_finished, permission_idle_seconds, post_ticket_idle_seconds, permission_prompts, updated_at)
       VALUES (?, ?, ?, ?, ?, ?, ?)
       ON CONFLICT(user_id) DO UPDATE SET
         victory_noise_seconds = MAX(victory_noise_seconds, excluded.victory_noise_seconds),
         loops_finished = MAX(loops_finished, excluded.loops_finished),
         permission_idle_seconds = MAX(permission_idle_seconds, excluded.permission_idle_seconds),
         post_ticket_idle_seconds = MAX(post_ticket_idle_seconds, excluded.post_ticket_idle_seconds),
         permission_prompts = MAX(permission_prompts, excluded.permission_prompts),
         updated_at = excluded.updated_at`
    )
    .run(
      userId,
      clean(stats.victory_noise_seconds), clean(stats.loops_finished),
      clean(stats.permission_idle_seconds), clean(stats.post_ticket_idle_seconds),
      clean(stats.permission_prompts),
      new Date().toISOString()
    );
}

// MARK: stats

function streakDays(userId: number): number {
  const rows = db()
    .prepare(
      "SELECT DISTINCT substr(occurred_at, 1, 10) AS day FROM events WHERE user_id = ? AND event_type = 'completion' ORDER BY day DESC LIMIT 366"
    )
    .all(userId) as unknown as { day: string }[];
  if (rows.length === 0) return 0;
  const days = rows.map((r) => r.day);
  const today = new Date().toISOString().slice(0, 10);
  const yesterday = new Date(Date.now() - 86_400_000).toISOString().slice(0, 10);
  if (days[0] !== today && days[0] !== yesterday) return 0;
  let streak = 1;
  for (let i = 1; i < days.length; i += 1) {
    const expected = new Date(Date.parse(days[i - 1] + "T00:00:00Z") - 86_400_000).toISOString().slice(0, 10);
    if (days[i] !== expected) break;
    streak += 1;
  }
  return streak;
}

function sourceCounts(userId: number): Record<string, number> {
  const rows = db()
    .prepare("SELECT source, COUNT(*) AS n FROM events WHERE user_id = ? AND event_type = 'completion' GROUP BY source")
    .all(userId) as unknown as { source: string; n: number }[];
  const counts: Record<string, number> = {};
  for (const r of rows) counts[r.source] = Number(r.n);
  return counts;
}

function topModel(userId: number): string | null {
  const row = db()
    .prepare(
      "SELECT model_name, COUNT(*) AS n FROM events WHERE user_id = ? AND model_name IS NOT NULL GROUP BY model_name ORDER BY n DESC LIMIT 1"
    )
    .get(userId) as unknown as { model_name: string } | undefined;
  return row?.model_name ?? null;
}

export function profileStats(user: User): ProfileStats {
  const tickets = db()
    .prepare("SELECT COUNT(*) AS n FROM events WHERE user_id = ? AND event_type = 'completion'")
    .get(user.id) as unknown as { n: number };
  const stats = db().prepare("SELECT * FROM user_stats WHERE user_id = ?").get(user.id) as unknown as
    | { victory_noise_seconds: number; loops_finished: number; permission_idle_seconds: number; post_ticket_idle_seconds: number; permission_prompts: number }
    | undefined;
  const counts = sourceCounts(user.id);
  const favorite = Object.entries(counts).sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]))[0]?.[0] ?? null;
  const prompts = Number(stats?.permission_prompts ?? 0);
  const permissionIdle = Number(stats?.permission_idle_seconds ?? 0);
  // "Night" = 06:00–11:59 UTC, roughly 2 AM in US timezones. Approximate on
  // purpose; the roast matters more than the astronomy.
  const night = db()
    .prepare(
      "SELECT COUNT(*) AS n FROM events WHERE user_id = ? AND event_type = 'completion' AND CAST(substr(occurred_at, 12, 2) AS INTEGER) BETWEEN 6 AND 11"
    )
    .get(user.id) as unknown as { n: number };
  return {
    user_id: user.id,
    username: user.username,
    display_name: user.display_name,
    avatar_ext: user.avatar_ext,
    bio: user.bio,
    visibility: user.visibility,
    created_at: user.created_at,
    tickets_completed: Number(tickets.n),
    victory_noise_seconds: Number(stats?.victory_noise_seconds ?? 0),
    loops_finished: Number(stats?.loops_finished ?? 0),
    permission_idle_seconds: permissionIdle,
    post_ticket_idle_seconds: Number(stats?.post_ticket_idle_seconds ?? 0),
    permission_prompts: prompts,
    avg_permission_response_seconds: prompts > 0 ? permissionIdle / prompts : null,
    current_streak_days: streakDays(user.id),
    last_active_at: user.last_active_at,
    favorite_tool: favorite,
    top_model: topModel(user.id),
    source_counts: counts,
    night_completions: Number(night.n),
    badge_count: badgeCount(user.id),
  };
}

// MARK: badge evaluation

/// Checks every badge definition against current data and awards the missing
/// ones. Idempotent (see awardBadge). Returns newly awarded badge keys.
export function evaluateBadges(user: User): string[] {
  const stats = profileStats(user);
  const weekly = weeklyStats(user.id);
  const totalEvents = Number(
    (db().prepare("SELECT COUNT(*) AS n FROM events WHERE user_id = ?").get(user.id) as unknown as { n: number }).n
  );
  const maxDay = db()
    .prepare(
      "SELECT COUNT(*) AS n FROM events WHERE user_id = ? AND event_type = 'completion' GROUP BY substr(occurred_at, 1, 10) ORDER BY n DESC LIMIT 1"
    )
    .get(user.id) as unknown as { n: number } | undefined;
  const maxWeekSources = db()
    .prepare(
      `SELECT COUNT(DISTINCT source) AS n FROM events
       WHERE user_id = ? AND event_type = 'completion'
       GROUP BY strftime('%Y-%W', occurred_at) ORDER BY n DESC LIMIT 1`
    )
    .get(user.id) as unknown as { n: number } | undefined;
  const reflexDay = db()
    .prepare(
      `SELECT COUNT(*) AS n, AVG(idle_seconds) AS avg FROM events
       WHERE user_id = ? AND event_type = 'permission_wait_end' AND idle_seconds IS NOT NULL
       GROUP BY substr(occurred_at, 1, 10) HAVING n >= 5 AND avg <= 15 LIMIT 1`
    )
    .get(user.id) as unknown as { n: number } | undefined;

  const ctx: PersonalityBadgeContext = {
    stats,
    weekly,
    totalEvents,
    maxTicketsInOneDay: Number(maxDay?.n ?? 0),
    maxSourcesInOneWeek: Number(maxWeekSources?.n ?? 0),
    hasReflexDay: reflexDay != null,
    friendCount: friendsOf(user.id).length,
  };
  const newlyAwarded: string[] = [];
  for (const def of BADGE_DEFS) {
    if (def.check(ctx) && awardBadge(user.id, def.key)) {
      newlyAwarded.push(def.key);
    }
  }
  return newlyAwarded;
}

// MARK: badges

export interface Badge {
  badge_key: string;
  awarded_at: string;
}

export function badgesOf(userId: number): Badge[] {
  return db()
    .prepare("SELECT badge_key, awarded_at FROM badges WHERE user_id = ? ORDER BY awarded_at DESC")
    .all(userId) as unknown as Badge[];
}

/// Idempotent: UNIQUE(user_id, badge_key) makes re-awarding a no-op.
/// Returns true only when the badge was newly awarded.
export function awardBadge(userId: number, badgeKey: string): boolean {
  const result = db()
    .prepare("INSERT OR IGNORE INTO badges (user_id, badge_key, awarded_at) VALUES (?, ?, ?)")
    .run(userId, badgeKey, new Date().toISOString());
  return Number(result.changes) > 0;
}

export function badgeCount(userId: number): number {
  const row = db().prepare("SELECT COUNT(*) AS n FROM badges WHERE user_id = ?").get(userId) as unknown as { n: number };
  return Number(row.n);
}

// MARK: weekly stats (last 7 days, derived from events)

export interface WeeklyStats {
  completions: number;
  noise_seconds: number; // from playback_stop duration_seconds — only as good as synced events
  permission_idle: number;
  post_ticket_idle: number;
  prompts: number;
  top_tool: string | null;
  sources: Record<string, number>;
  most_chaotic_day: { day: string; completions: number; idle: number } | null;
}

export function weeklyStats(userId: number): WeeklyStats {
  const since = new Date(Date.now() - 7 * 86_400_000).toISOString();
  const rows = db()
    .prepare(
      `SELECT substr(occurred_at, 1, 10) AS day, source, event_type, idle_category, idle_seconds, duration_seconds
       FROM events WHERE user_id = ? AND occurred_at >= ?`
    )
    .all(userId, since) as unknown as {
      day: string; source: string; event_type: string;
      idle_category: string | null; idle_seconds: number | null; duration_seconds: number | null;
    }[];

  const result: WeeklyStats = {
    completions: 0, noise_seconds: 0, permission_idle: 0, post_ticket_idle: 0,
    prompts: 0, top_tool: null, sources: {}, most_chaotic_day: null,
  };
  const byDay = new Map<string, { completions: number; idle: number }>();
  for (const r of rows) {
    const d = byDay.get(r.day) ?? { completions: 0, idle: 0 };
    if (r.event_type === "completion") {
      result.completions += 1;
      result.sources[r.source] = (result.sources[r.source] ?? 0) + 1;
      d.completions += 1;
    }
    if (r.event_type === "permission_wait_start") result.prompts += 1;
    if (r.event_type === "playback_stop") result.noise_seconds += Number(r.duration_seconds ?? 0);
    if (r.idle_category === "permission_idle") {
      result.permission_idle += Number(r.idle_seconds ?? 0);
      d.idle += Number(r.idle_seconds ?? 0);
    }
    if (r.idle_category === "post_ticket_idle") {
      result.post_ticket_idle += Number(r.idle_seconds ?? 0);
      d.idle += Number(r.idle_seconds ?? 0);
    }
    byDay.set(r.day, d);
  }
  result.top_tool = Object.entries(result.sources).sort((a, b) => b[1] - a[1])[0]?.[0] ?? null;
  let chaotic: WeeklyStats["most_chaotic_day"] = null;
  for (const [day, d] of byDay) {
    const score = d.completions + d.idle / 60;
    if (!chaotic || score > chaotic.completions + chaotic.idle / 60) {
      chaotic = { day, completions: d.completions, idle: d.idle };
    }
  }
  result.most_chaotic_day = chaotic;
  return result;
}

// MARK: today / dashboard

export function todayStats(userId: number): { tickets: number; permission_idle: number; post_ticket_idle: number; prompts: number; top_tool: string | null } {
  const today = new Date().toISOString().slice(0, 10);
  const rows = db()
    .prepare("SELECT source, event_type, idle_category, idle_seconds FROM events WHERE user_id = ? AND substr(occurred_at, 1, 10) = ?")
    .all(userId, today) as unknown as { source: string; event_type: string; idle_category: string | null; idle_seconds: number | null }[];
  let tickets = 0;
  let permissionIdle = 0;
  let postTicketIdle = 0;
  let prompts = 0;
  const bySource: Record<string, number> = {};
  for (const r of rows) {
    if (r.event_type === "completion") {
      tickets += 1;
      bySource[r.source] = (bySource[r.source] ?? 0) + 1;
    }
    if (r.event_type === "permission_wait_start") prompts += 1;
    if (r.idle_category === "permission_idle") permissionIdle += Number(r.idle_seconds ?? 0);
    if (r.idle_category === "post_ticket_idle") postTicketIdle += Number(r.idle_seconds ?? 0);
  }
  const topTool = Object.entries(bySource).sort((a, b) => b[1] - a[1])[0]?.[0] ?? null;
  return { tickets, permission_idle: permissionIdle, post_ticket_idle: postTicketIdle, prompts, top_tool: topTool };
}

// MARK: bulk stats (leaderboards) — one query per aggregate, not per user

/// Computes ProfileStats for many users without the per-user query storm:
/// each aggregate is a single GROUP BY over the indexed events table. Streaks
/// remain per-user (bounded, index-backed) — the one documented exception.
export function profileStatsBulk(users: User[]): Map<number, ProfileStats> {
  const ids = new Set(users.map((u) => u.id));
  const ticketRows = db()
    .prepare("SELECT user_id, COUNT(*) AS n FROM events WHERE event_type = 'completion' GROUP BY user_id")
    .all() as unknown as { user_id: number; n: number }[];
  const nightRows = db()
    .prepare(
      "SELECT user_id, COUNT(*) AS n FROM events WHERE event_type = 'completion' AND CAST(substr(occurred_at, 12, 2) AS INTEGER) BETWEEN 6 AND 11 GROUP BY user_id"
    )
    .all() as unknown as { user_id: number; n: number }[];
  const sourceRows = db()
    .prepare("SELECT user_id, source, COUNT(*) AS n FROM events WHERE event_type = 'completion' GROUP BY user_id, source")
    .all() as unknown as { user_id: number; source: string; n: number }[];
  const badgeRows = db()
    .prepare("SELECT user_id, COUNT(*) AS n FROM badges GROUP BY user_id")
    .all() as unknown as { user_id: number; n: number }[];
  const statRows = db().prepare("SELECT * FROM user_stats").all() as unknown as {
    user_id: number; victory_noise_seconds: number; loops_finished: number;
    permission_idle_seconds: number; post_ticket_idle_seconds: number; permission_prompts: number;
  }[];

  const tickets = new Map(ticketRows.map((r) => [r.user_id, Number(r.n)]));
  const nights = new Map(nightRows.map((r) => [r.user_id, Number(r.n)]));
  const badges = new Map(badgeRows.map((r) => [r.user_id, Number(r.n)]));
  const stats = new Map(statRows.map((r) => [r.user_id, r]));
  const sources = new Map<number, Record<string, number>>();
  for (const r of sourceRows) {
    if (!ids.has(r.user_id)) continue;
    const entry = sources.get(r.user_id) ?? {};
    entry[r.source] = Number(r.n);
    sources.set(r.user_id, entry);
  }

  const result = new Map<number, ProfileStats>();
  for (const user of users) {
    const s = stats.get(user.id);
    const counts = sources.get(user.id) ?? {};
    const favorite = Object.entries(counts).sort((a, b) => b[1] - a[1] || a[0].localeCompare(b[0]))[0]?.[0] ?? null;
    const prompts = Number(s?.permission_prompts ?? 0);
    const permissionIdle = Number(s?.permission_idle_seconds ?? 0);
    result.set(user.id, {
      user_id: user.id,
      username: user.username,
      display_name: user.display_name,
      avatar_ext: user.avatar_ext,
      bio: user.bio,
      visibility: user.visibility,
      created_at: user.created_at,
      tickets_completed: tickets.get(user.id) ?? 0,
      victory_noise_seconds: Number(s?.victory_noise_seconds ?? 0),
      loops_finished: Number(s?.loops_finished ?? 0),
      permission_idle_seconds: permissionIdle,
      post_ticket_idle_seconds: Number(s?.post_ticket_idle_seconds ?? 0),
      permission_prompts: prompts,
      avg_permission_response_seconds: prompts > 0 ? permissionIdle / prompts : null,
      current_streak_days: streakDays(user.id),
      last_active_at: user.last_active_at,
      favorite_tool: favorite,
      top_model: null, // omitted on boards (no model data syncs yet); profiles compute it
      source_counts: counts,
      night_completions: nights.get(user.id) ?? 0,
      badge_count: badges.get(user.id) ?? 0,
    });
  }
  return result;
}

// MARK: leaderboards

export type BoardKey =
  | "tickets" | "streak" | "permission"
  | "loops" | "noise" | "idle" | "weeklychaos"
  | "level" | "chaos" | "badges"
  | "claude" | "codex" | "gemini" | "grok"
  | "friends";

const CHAOS_BOARDS: Set<BoardKey> = new Set(["loops", "noise", "idle", "weeklychaos", "chaos"]);

export const BOARD_GROUPS: { group: string; boards: { key: BoardKey; label: string; note?: string }[] }[] = [
  {
    group: "Productive",
    boards: [
      { key: "tickets", label: "Most tickets" },
      { key: "streak", label: "Current streak" },
      { key: "permission", label: "Fastest permission response" },
    ],
  },
  {
    group: "Chaotic",
    boards: [
      { key: "loops", label: "Most loops endured" },
      { key: "noise", label: "Most victory noise", note: "Dedication, not productivity." },
      { key: "idle", label: "Most post-ticket idle", note: "The wall of shame. Worn proudly." },
      { key: "weeklychaos", label: "Weekly chaos", note: "This week's combined noise and idle. Resets constantly, like its participants." },
    ],
  },
  {
    group: "Identity",
    boards: [
      { key: "level", label: "Wrangler level", note: "Fake-serious. Not for performance reviews." },
      { key: "chaos", label: "Chaos Index" },
      { key: "badges", label: "Badge count" },
    ],
  },
  {
    group: "By tool",
    boards: [
      { key: "claude", label: "Top Claude users" },
      { key: "codex", label: "Top Codex users" },
      { key: "gemini", label: "Top Gemini users" },
      { key: "grok", label: "Top Grok users" },
    ],
  },
];

/// Weekly chaos score: this week's noise plus both idle buckets, in seconds.
export function weeklyChaosScore(userId: number): number {
  const w = weeklyStats(userId);
  return w.noise_seconds + w.permission_idle + w.post_ticket_idle;
}

export const BOARD_PAGE_SIZE = 25;

export interface BoardPage {
  rows: ProfileStats[];
  page: number;
  totalPages: number;
  totalRows: number;
}

export function leaderboard(board: BoardKey, viewer: User | null, page = 1): BoardPage {
  const rows = boardRows(board, viewer);
  const totalRows = rows.length;
  const totalPages = Math.max(1, Math.ceil(totalRows / BOARD_PAGE_SIZE));
  const safePage = Math.min(Math.max(1, page), totalPages);
  return {
    rows: rows.slice((safePage - 1) * BOARD_PAGE_SIZE, safePage * BOARD_PAGE_SIZE),
    page: safePage,
    totalPages,
    totalRows,
  };
}

/// Full ordered board. Ranking needs every eligible user's aggregates, but
/// they come from bulk GROUP BY queries (profileStatsBulk), not per-user
/// query storms, and pages render only a slice. Deferred optimization
/// (documented in the README): materialized per-user aggregates to make this
/// a single ORDER BY ... LIMIT query.
function boardRows(board: BoardKey, viewer: User | null): ProfileStats[] {
  let users = db().prepare("SELECT * FROM users").all() as unknown as User[];
  if (board === "friends") {
    if (!viewer) return [];
    const ids = new Set([viewer.id, ...friendsOf(viewer.id).map((f) => f.id)]);
    users = users.filter((u) => ids.has(u.id));
  } else {
    users = users.filter((u) => u.visibility === "public" || (viewer && u.id === viewer.id));
    users = users.filter((u) => u.on_leaderboards === 1);
  }
  if (CHAOS_BOARDS.has(board)) users = users.filter((u) => u.on_chaos_boards === 1);
  if (board === "level" || board === "chaos") users = users.filter((u) => u.show_ratings === 1);
  if (board === "badges") users = users.filter((u) => u.show_badges === 1);

  const bulk = profileStatsBulk(users);
  let rows = users.map((u) => bulk.get(u.id)!);

  const byTickets = (a: ProfileStats, b: ProfileStats) =>
    b.tickets_completed - a.tickets_completed || b.current_streak_days - a.current_streak_days || a.username.localeCompare(b.username);

  switch (board) {
    case "tickets":
    case "friends":
      rows.sort(byTickets);
      break;
    case "streak":
      rows.sort((a, b) => b.current_streak_days - a.current_streak_days || byTickets(a, b));
      break;
    case "permission":
      rows = rows.filter((r) => r.avg_permission_response_seconds != null);
      rows.sort((a, b) => (a.avg_permission_response_seconds ?? 0) - (b.avg_permission_response_seconds ?? 0));
      break;
    case "loops":
      rows.sort((a, b) => b.loops_finished - a.loops_finished || byTickets(a, b));
      break;
    case "noise":
      rows.sort((a, b) => b.victory_noise_seconds - a.victory_noise_seconds || byTickets(a, b));
      break;
    case "idle":
      rows.sort((a, b) => b.post_ticket_idle_seconds - a.post_ticket_idle_seconds || byTickets(a, b));
      break;
    case "weeklychaos":
      rows = rows.filter((r) => weeklyChaosScore(r.user_id) > 0);
      rows.sort((a, b) => weeklyChaosScore(b.user_id) - weeklyChaosScore(a.user_id) || byTickets(a, b));
      break;
    case "level":
      rows.sort((a, b) => computeRatings(b).level - computeRatings(a).level || byTickets(a, b));
      break;
    case "chaos":
      rows.sort((a, b) => computeRatings(b).chaosIndex - computeRatings(a).chaosIndex || byTickets(a, b));
      break;
    case "badges":
      rows = rows.filter((r) => r.badge_count > 0);
      rows.sort((a, b) => b.badge_count - a.badge_count || byTickets(a, b));
      break;
    case "claude":
    case "codex":
    case "gemini":
    case "grok":
      rows = rows.filter((r) => (r.source_counts[board] ?? 0) > 0);
      rows.sort((a, b) => (b.source_counts[board] ?? 0) - (a.source_counts[board] ?? 0) || byTickets(a, b));
      break;
  }
  return rows;
}

export function rankOf(username: string): number | null {
  const i = boardRows("tickets", null).findIndex((r) => r.username === username);
  return i >= 0 ? i + 1 : null;
}

// MARK: activity feed

export interface ActivityItem {
  username: string;
  display_name: string | null;
  day: string;
  text: string;
}

/// Summarized, privacy-safe activity derived from events: counts and idle
/// totals per user per day. Never raw paths, prompts, code, or outputs.
export function activityFor(users: User[], dayLimit = 10, itemLimit = 40): ActivityItem[] {
  const items: ActivityItem[] = [];
  const since = new Date(Date.now() - dayLimit * 86_400_000).toISOString();
  for (const user of users) {
    const rows = db()
      .prepare(
        `SELECT substr(occurred_at, 1, 10) AS day, source, event_type, idle_category, idle_seconds
         FROM events WHERE user_id = ? AND occurred_at >= ? ORDER BY occurred_at DESC`
      )
      .all(user.id, since) as unknown as { day: string; source: string; event_type: string; idle_category: string | null; idle_seconds: number | null }[];
    const byDay = new Map<string, { tickets: number; bySource: Record<string, number>; permIdle: number; prompts: number }>();
    for (const r of rows) {
      const d = byDay.get(r.day) ?? { tickets: 0, bySource: {}, permIdle: 0, prompts: 0 };
      if (r.event_type === "completion") {
        d.tickets += 1;
        d.bySource[r.source] = (d.bySource[r.source] ?? 0) + 1;
      }
      if (r.event_type === "permission_wait_start") d.prompts += 1;
      if (r.idle_category === "permission_idle") d.permIdle += Number(r.idle_seconds ?? 0);
      byDay.set(r.day, d);
    }
    for (const [day, d] of byDay) {
      if (d.tickets > 0) {
        const top = Object.entries(d.bySource).sort((a, b) => b[1] - a[1])[0]?.[0];
        items.push({
          username: user.username,
          display_name: user.display_name,
          day,
          text: `completed ${d.tickets} ticket${d.tickets === 1 ? "" : "s"}${top ? ` (mostly ${top})` : ""}`,
        });
      }
      if (d.prompts > 0 && d.permIdle > 0) {
        items.push({
          username: user.username,
          display_name: user.display_name,
          day,
          text: `waited ${formatNoise(d.permIdle)} across ${d.prompts} permission prompt${d.prompts === 1 ? "" : "s"}`,
        });
      }
    }
    const streak = streakDays(user.id);
    if (streak >= 2) {
      items.push({
        username: user.username,
        display_name: user.display_name,
        day: new Date().toISOString().slice(0, 10),
        text: `is on a ${streak}-day streak`,
      });
    }
    // Badge unlocks (respecting the user's badge visibility flag).
    if (user.show_badges === 1) {
      const recentBadges = db()
        .prepare("SELECT badge_key, awarded_at FROM badges WHERE user_id = ? AND awarded_at >= ?")
        .all(user.id, since) as unknown as { badge_key: string; awarded_at: string }[];
      for (const b of recentBadges) {
        const def = BADGE_BY_KEY[b.badge_key];
        if (!def) continue;
        items.push({
          username: user.username,
          display_name: user.display_name,
          day: b.awarded_at.slice(0, 10),
          text: `unlocked the badge “${def.name}”`,
        });
      }
    }
  }
  items.sort((a, b) => b.day.localeCompare(a.day) || a.username.localeCompare(b.username));
  return items.slice(0, itemLimit);
}

export function publicUsers(): User[] {
  return (db().prepare("SELECT * FROM users WHERE visibility = 'public'").all() as unknown as User[]);
}

// MARK: formatting shared by pages

export function formatNoise(seconds: number): string {
  const s = Math.round(seconds);
  const h = Math.floor(s / 3600);
  const m = Math.floor((s % 3600) / 60);
  const sec = s % 60;
  if (h > 0) return `${h}h ${m}m`;
  if (m > 0) return `${m}m ${sec}s`;
  return `${sec}s`;
}
