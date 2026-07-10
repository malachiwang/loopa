// SQLite via Node's built-in node:sqlite — no native dependencies, no
// services. The database file lives in web/data/ (gitignored). For a real
// deployment this maps cleanly onto any SQLite host or a Postgres port.
import { DatabaseSync } from "node:sqlite";
import { mkdirSync } from "node:fs";
import path from "node:path";
import crypto from "node:crypto";

export interface User {
  id: number;
  username: string;
  display_name: string | null;
  token: string;
  created_at: string;
  last_active_at: string | null;
}

export interface IncomingEvent {
  event_id: string;
  source: string;
  event_name: string;
  occurred_at: string;
  project_alias?: string | null;
}

export interface ProfileStats {
  username: string;
  display_name: string | null;
  tickets_completed: number;
  victory_noise_seconds: number;
  loops_finished: number;
  current_streak_days: number;
  last_active_at: string | null;
  favorite_tool: string | null;
}

export const KNOWN_SOURCES = ["claude", "codex", "gemini", "grok", "manual", "unknown"];

// Survive Next.js dev-mode module reloads with a single connection.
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
  `);
  globalStore.__loopaDB = handle;
  return handle;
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
  return (db().prepare("SELECT * FROM users WHERE username = ?").get(username) as User | undefined) ?? null;
}

export function userByToken(token: string): User | null {
  if (!token) return null;
  return (db().prepare("SELECT * FROM users WHERE token = ?").get(token) as User | undefined) ?? null;
}

// MARK: events (idempotent on event id)

export function recordEvents(userId: number, events: IncomingEvent[]): { accepted: number; duplicates: number } {
  const insert = db().prepare(
    "INSERT OR IGNORE INTO events (id, user_id, source, event_name, occurred_at, project_alias, created_at) VALUES (?, ?, ?, ?, ?, ?, ?)"
  );
  const now = new Date().toISOString();
  let accepted = 0;
  for (const e of events) {
    const result = insert.run(e.event_id, userId, e.source, e.event_name, e.occurred_at, e.project_alias ?? null, now);
    if (Number(result.changes) > 0) accepted += 1;
  }
  db().prepare("UPDATE users SET last_active_at = ? WHERE id = ?").run(now, userId);
  return { accepted, duplicates: events.length - accepted };
}

// Lifetime counters are absolute values from the app; MAX-merge keeps
// re-sending idempotent (a duplicate sync can never inflate anything).
export function mergeStats(userId: number, victoryNoiseSeconds: number, loopsFinished: number) {
  db()
    .prepare(
      `INSERT INTO user_stats (user_id, victory_noise_seconds, loops_finished, updated_at)
       VALUES (?, ?, ?, ?)
       ON CONFLICT(user_id) DO UPDATE SET
         victory_noise_seconds = MAX(victory_noise_seconds, excluded.victory_noise_seconds),
         loops_finished = MAX(loops_finished, excluded.loops_finished),
         updated_at = excluded.updated_at`
    )
    .run(userId, Math.max(0, victoryNoiseSeconds), Math.max(0, loopsFinished), new Date().toISOString());
}

// MARK: stats

function streakDays(userId: number): number {
  const rows = db()
    .prepare(
      "SELECT DISTINCT substr(occurred_at, 1, 10) AS day FROM events WHERE user_id = ? ORDER BY day DESC LIMIT 366"
    )
    .all(userId) as { day: string }[];
  if (rows.length === 0) return 0;
  const days = rows.map((r) => r.day);
  const today = new Date().toISOString().slice(0, 10);
  const yesterday = new Date(Date.now() - 86_400_000).toISOString().slice(0, 10);
  // A streak is alive if it includes today or yesterday (UTC).
  if (days[0] !== today && days[0] !== yesterday) return 0;
  let streak = 1;
  for (let i = 1; i < days.length; i += 1) {
    const expected = new Date(Date.parse(days[i - 1] + "T00:00:00Z") - 86_400_000).toISOString().slice(0, 10);
    if (days[i] !== expected) break;
    streak += 1;
  }
  return streak;
}

function favoriteTool(userId: number): string | null {
  const row = db()
    .prepare(
      "SELECT source, COUNT(*) AS n FROM events WHERE user_id = ? GROUP BY source ORDER BY n DESC, source ASC LIMIT 1"
    )
    .get(userId) as { source: string; n: number } | undefined;
  return row?.source ?? null;
}

export function profileStats(user: User): ProfileStats {
  const tickets = db().prepare("SELECT COUNT(*) AS n FROM events WHERE user_id = ?").get(user.id) as { n: number };
  const stats = db().prepare("SELECT * FROM user_stats WHERE user_id = ?").get(user.id) as
    | { victory_noise_seconds: number; loops_finished: number }
    | undefined;
  return {
    username: user.username,
    display_name: user.display_name,
    tickets_completed: Number(tickets.n),
    victory_noise_seconds: Number(stats?.victory_noise_seconds ?? 0),
    loops_finished: Number(stats?.loops_finished ?? 0),
    current_streak_days: streakDays(user.id),
    last_active_at: user.last_active_at,
    favorite_tool: favoriteTool(user.id),
  };
}

export function leaderboard(): ProfileStats[] {
  const users = db().prepare("SELECT * FROM users").all() as unknown as User[];
  return users
    .map(profileStats)
    .sort(
      (a, b) =>
        b.tickets_completed - a.tickets_completed ||
        b.current_streak_days - a.current_streak_days ||
        a.username.localeCompare(b.username)
    );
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
