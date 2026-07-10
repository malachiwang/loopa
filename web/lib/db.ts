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

export interface User {
  id: number;
  username: string;
  display_name: string | null;
  bio: string | null;
  visibility: string; // public | friends | private
  token: string;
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
  username: string;
  display_name: string | null;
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
  `);
  // v0.3 migrations (no-ops on fresh databases).
  ensureColumn(handle, "users", "bio", "bio TEXT");
  ensureColumn(handle, "users", "visibility", "visibility TEXT NOT NULL DEFAULT 'public'");
  ensureColumn(handle, "events", "event_type", "event_type TEXT NOT NULL DEFAULT 'completion'");
  ensureColumn(handle, "events", "model_name", "model_name TEXT");
  ensureColumn(handle, "events", "idle_category", "idle_category TEXT");
  ensureColumn(handle, "events", "idle_seconds", "idle_seconds INTEGER");
  ensureColumn(handle, "events", "duration_seconds", "duration_seconds INTEGER");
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

export function getOrCreateUser(username: string, displayName?: string | null): User {
  const existing = userByUsername(username);
  if (existing) return existing;
  const token = crypto.randomBytes(24).toString("hex");
  const now = new Date().toISOString();
  db()
    .prepare("INSERT INTO users (username, display_name, token, created_at) VALUES (?, ?, ?, ?)")
    .run(username, displayName ?? null, token, now);
  return userByUsername(username)!;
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
  return {
    username: user.username,
    display_name: user.display_name,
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
  };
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

// MARK: leaderboards

export type BoardKey =
  | "tickets" | "streak" | "permission"
  | "loops" | "noise" | "idle"
  | "claude" | "codex" | "gemini" | "grok"
  | "friends";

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

export function leaderboard(board: BoardKey, viewer: User | null): ProfileStats[] {
  let users = db().prepare("SELECT * FROM users").all() as unknown as User[];
  if (board === "friends") {
    if (!viewer) return [];
    const ids = new Set([viewer.id, ...friendsOf(viewer.id).map((f) => f.id)]);
    users = users.filter((u) => ids.has(u.id));
  } else {
    // Public boards show public profiles (and the viewer, who always sees themself).
    users = users.filter((u) => u.visibility === "public" || (viewer && u.id === viewer.id));
  }
  let rows = users.map(profileStats);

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
  const rows = leaderboard("tickets", null);
  const i = rows.findIndex((r) => r.username === username);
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
