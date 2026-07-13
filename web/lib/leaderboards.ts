import { db, friendsOf, type User } from "./db";

export type LeaderboardPeriod = "today" | "week" | "all";
export type LeaderboardTab = "for-you" | "global" | "agents" | "sounds" | "chaos" | "friends" | "club";
export type LeaderboardTone = "accent" | "paused" | "working" | "idle";
export type MetricKind = "count" | "duration" | "days" | "tools" | "recent";

export interface BoardDefinition {
  id: string;
  tab: Exclude<LeaderboardTab, "for-you" | "sounds">;
  title: string;
  subtitle: string;
  metric: MetricKind;
  tone: LeaderboardTone;
  valueSQL: string;
  eventWhere?: string;
  chaos?: boolean;
  countUnit?: string;
}

export interface RankedLeaderboardRow {
  rank: number;
  user_id: number;
  username: string;
  display_name: string | null;
  avatar_ext: string | null;
  value: number;
}

export interface BoardResult {
  definition: BoardDefinition;
  rows: RankedLeaderboardRow[];
  viewerRow: RankedLeaderboardRow | null;
  totalRows: number;
}

export const PERIOD_LABELS: Record<LeaderboardPeriod, string> = {
  today: "Today",
  week: "This Week",
  all: "All Time",
};

export const BOARD_DEFINITIONS: BoardDefinition[] = [
  { id: "loops", tab: "global", title: "Loops Endured", subtitle: "Completed agent runs. The basic unit of damage.", metric: "count", tone: "accent", valueSQL: "COUNT(*)", eventWhere: "e.event_type = 'completion'", countUnit: "loop" },
  { id: "noise", tab: "global", title: "Victory Noise", subtitle: "Measured completion playback time.", metric: "duration", tone: "accent", valueSQL: "SUM(COALESCE(e.duration_seconds, 0))", eventWhere: "e.event_type = 'playback_stop'", chaos: true },
  { id: "active-days", tab: "global", title: "Active Days", subtitle: "Distinct UTC days with Loopa activity.", metric: "days", tone: "idle", valueSQL: "COUNT(DISTINCT substr(e.occurred_at, 1, 10))" },
  { id: "recent", tab: "global", title: "Most Recent Loopers", subtitle: "Latest recorded activity in this window.", metric: "recent", tone: "idle", valueSQL: "CAST(strftime('%s', MAX(e.occurred_at)) AS INTEGER)" },

  { id: "claude", tab: "agents", title: "Claude Code Done Events", subtitle: "Completed Claude Code runs.", metric: "count", tone: "accent", valueSQL: "COUNT(*)", eventWhere: "e.event_type = 'completion' AND e.source = 'claude'", countUnit: "done event" },
  { id: "codex", tab: "agents", title: "Codex Completion Loops", subtitle: "Completed Codex runs.", metric: "count", tone: "working", valueSQL: "COUNT(*)", eventWhere: "e.event_type = 'completion' AND e.source = 'codex'", countUnit: "loop" },
  { id: "gemini", tab: "agents", title: "Gemini CLI Completion Loops", subtitle: "Completed Gemini CLI runs.", metric: "count", tone: "working", valueSQL: "COUNT(*)", eventWhere: "e.event_type = 'completion' AND e.source = 'gemini'", countUnit: "loop" },
  { id: "multi-agent", tab: "agents", title: "Multi-Agent Circus", subtitle: "Distinct supported agents used; total completions break ties.", metric: "tools", tone: "working", valueSQL: "COUNT(DISTINCT e.source) * 1000000 + COUNT(*)", eventWhere: "e.event_type = 'completion' AND e.source IN ('claude', 'codex', 'gemini')" },

  { id: "permission", tab: "chaos", title: "Permission Goblins", subtitle: "Most time spent waiting on human input.", metric: "duration", tone: "paused", valueSQL: "SUM(COALESCE(e.idle_seconds, 0))", eventWhere: "e.idle_category = 'permission_idle'", chaos: true },
  { id: "post-idle", tab: "chaos", title: "Post-Ticket Ghosts", subtitle: "Agent finished. User vanished.", metric: "duration", tone: "idle", valueSQL: "SUM(COALESCE(e.idle_seconds, 0))", eventWhere: "e.idle_category = 'post_ticket_idle'", chaos: true },
  { id: "late-night", tab: "chaos", title: "Late Night Loops", subtitle: "Completions from midnight–5 AM UTC. Seek help, or don’t.", metric: "count", tone: "working", valueSQL: "COUNT(*)", eventWhere: "e.event_type = 'completion' AND CAST(substr(e.occurred_at, 12, 2) AS INTEGER) BETWEEN 0 AND 4", chaos: true, countUnit: "late loop" },
  { id: "alarms", tab: "chaos", title: "Alarm Enjoyers", subtitle: "Permission waits endured with disturbing patience.", metric: "count", tone: "paused", valueSQL: "COUNT(*)", eventWhere: "e.event_type = 'permission_wait_start'", chaos: true, countUnit: "permission wait" },
  { id: "longest-noise", tab: "chaos", title: "Longest Victory Noise", subtitle: "Longest single measured playback segment.", metric: "duration", tone: "accent", valueSQL: "MAX(COALESCE(e.duration_seconds, 0))", eventWhere: "e.event_type = 'playback_stop'", chaos: true },

  { id: "friends-loops", tab: "friends", title: "Loops Endured", subtitle: "Completed runs inside your accepted circle.", metric: "count", tone: "accent", valueSQL: "COUNT(*)", eventWhere: "e.event_type = 'completion'", countUnit: "loop" },
  { id: "friends-noise", tab: "friends", title: "Victory Noise", subtitle: "Measured playback time inside your circle.", metric: "duration", tone: "accent", valueSQL: "SUM(COALESCE(e.duration_seconds, 0))", eventWhere: "e.event_type = 'playback_stop'", chaos: true },
  { id: "friends-permission", tab: "friends", title: "Permission Goblins", subtitle: "Permission idle among people you actually know.", metric: "duration", tone: "paused", valueSQL: "SUM(COALESCE(e.idle_seconds, 0))", eventWhere: "e.idle_category = 'permission_idle'", chaos: true },
  { id: "friends-ghosts", tab: "friends", title: "Post-Ticket Ghosts", subtitle: "Agent finished. Friend vanished.", metric: "duration", tone: "idle", valueSQL: "SUM(COALESCE(e.idle_seconds, 0))", eventWhere: "e.idle_category = 'post_ticket_idle'", chaos: true },
];

export const CLUB_BOARD_DEFINITIONS: BoardDefinition[] = [
  { ...BOARD_DEFINITIONS.find((board) => board.id === "loops")!, tab: "club", id: "club-loops" },
  { ...BOARD_DEFINITIONS.find((board) => board.id === "noise")!, tab: "club", id: "club-noise" },
  { ...BOARD_DEFINITIONS.find((board) => board.id === "permission")!, tab: "club", id: "club-permission" },
  { ...BOARD_DEFINITIONS.find((board) => board.id === "post-idle")!, tab: "club", id: "club-post-idle" },
  { ...BOARD_DEFINITIONS.find((board) => board.id === "claude")!, tab: "club", id: "club-claude" },
  { ...BOARD_DEFINITIONS.find((board) => board.id === "codex")!, tab: "club", id: "club-codex" },
  { ...BOARD_DEFINITIONS.find((board) => board.id === "gemini")!, tab: "club", id: "club-gemini" },
  { ...BOARD_DEFINITIONS.find((board) => board.id === "late-night")!, tab: "club", id: "club-late-night" },
  { ...BOARD_DEFINITIONS.find((board) => board.id === "multi-agent")!, tab: "club", id: "club-multi-agent" },
  { ...BOARD_DEFINITIONS.find((board) => board.id === "active-days")!, tab: "club", id: "club-active-days" },
];

export function periodStart(period: LeaderboardPeriod): string | null {
  if (period === "all") return null;
  const now = new Date();
  if (period === "today") return new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate())).toISOString();
  const day = now.getUTCDay();
  const mondayOffset = day === 0 ? 6 : day - 1;
  return new Date(Date.UTC(now.getUTCFullYear(), now.getUTCMonth(), now.getUTCDate() - mondayOffset)).toISOString();
}

function eligibleUsers(viewer: User | null, scope: "global" | "friends", chaos: boolean): User[] {
  const users = db().prepare("SELECT * FROM users WHERE on_leaderboards = 1").all() as unknown as User[];
  const friendIds = viewer ? new Set(friendsOf(viewer.id).map((friend) => friend.id)) : new Set<number>();
  return users.filter((user) => {
    if (chaos && user.on_chaos_boards !== 1) return false;
    if (scope === "friends" && (!viewer || (user.id !== viewer.id && !friendIds.has(user.id)))) return false;
    if (viewer?.id === user.id) return true;
    if (user.visibility === "public") return true;
    return user.visibility === "friends" && friendIds.has(user.id);
  });
}

export function runBoard(definition: BoardDefinition, period: LeaderboardPeriod, viewer: User | null, maxRows = 250): BoardResult {
  const scope = definition.tab === "friends" ? "friends" : "global";
  const users = eligibleUsers(viewer, scope, definition.chaos === true);
  return runBoardForUsers(definition, period, viewer, users, maxRows);
}

function runBoardForUsers(definition: BoardDefinition, period: LeaderboardPeriod, viewer: User | null, users: User[], maxRows: number): BoardResult {
  if (users.length === 0) return { definition, rows: [], viewerRow: null, totalRows: 0 };

  const ids = users.map((user) => user.id);
  const placeholders = ids.map(() => "?").join(",");
  const since = periodStart(period);
  const conditions = [`e.user_id IN (${placeholders})`];
  const params: (number | string)[] = [...ids];
  if (since) {
    conditions.push("e.occurred_at >= ?");
    params.push(since);
  }
  if (definition.eventWhere) conditions.push(definition.eventWhere);
  params.push(maxRows);

  const raw = db().prepare(
    `SELECT u.id AS user_id, u.username, u.display_name, u.avatar_ext,
            ${definition.valueSQL} AS metric_value
     FROM events e JOIN users u ON u.id = e.user_id
     WHERE ${conditions.join(" AND ")}
     GROUP BY u.id, u.username, u.display_name, u.avatar_ext
     HAVING metric_value > 0
     ORDER BY metric_value DESC, u.username ASC
     LIMIT ?`
  ).all(...params) as unknown as Array<Omit<RankedLeaderboardRow, "rank" | "value"> & { metric_value: number }>;

  const rows = raw.map((row, index) => ({ ...row, value: Number(row.metric_value), rank: index + 1 }));
  return {
    definition,
    rows,
    viewerRow: viewer ? rows.find((row) => row.user_id === viewer.id) ?? null : null,
    totalRows: rows.length,
  };
}

/// Runs a card set while loading eligible profiles/friend IDs only once for
/// normal boards and once for opt-in chaos boards. Each metric remains one
/// bounded SQL GROUP BY because their filters and aggregate types differ.
export function runBoards(definitions: BoardDefinition[], period: LeaderboardPeriod, viewer: User | null, maxRows = 250): BoardResult[] {
  const cache = new Map<string, User[]>();
  return definitions.map((definition) => {
    const scope = definition.tab === "friends" ? "friends" : "global";
    const key = `${scope}:${definition.chaos === true ? "chaos" : "normal"}`;
    let users = cache.get(key);
    if (!users) {
      users = eligibleUsers(viewer, scope, definition.chaos === true);
      cache.set(key, users);
    }
    return runBoardForUsers(definition, period, viewer, users, maxRows);
  });
}

/** Club membership is the visibility boundary. Existing leaderboard opt-outs
 * still apply, and chaos opt-outs are applied only to chaos definitions. */
export function runClubBoards(
  definitions: BoardDefinition[],
  period: LeaderboardPeriod,
  viewer: User,
  members: User[],
  maxRows = 250
): BoardResult[] {
  const regular = members.filter((member) => member.on_leaderboards === 1);
  const chaos = regular.filter((member) => member.on_chaos_boards === 1);
  return definitions.map((definition) =>
    runBoardForUsers(definition, period, viewer, definition.chaos ? chaos : regular, maxRows)
  );
}

export function boardsForTab(tab: LeaderboardTab, period: LeaderboardPeriod, viewer: User | null): BoardResult[] {
  if (tab === "for-you" || tab === "sounds") return [];
  if (tab === "friends" && !viewer) return [];
  return runBoards(BOARD_DEFINITIONS.filter((board) => board.tab === tab), period, viewer);
}

export function formatBoardValue(value: number, definition: BoardDefinition): string {
  const kind = definition.metric;
  if (kind === "duration") {
    const seconds = Math.round(value);
    const hours = Math.floor(seconds / 3600);
    const minutes = Math.floor((seconds % 3600) / 60);
    if (hours) return `${hours}h ${minutes}m`;
    if (minutes) return `${minutes}m ${seconds % 60}s`;
    return `${seconds}s`;
  }
  if (kind === "days") return `${value} day${value === 1 ? "" : "s"}`;
  if (kind === "tools") {
    const tools = Math.floor(value / 1_000_000);
    const loops = value % 1_000_000;
    return `${tools} agent${tools === 1 ? "" : "s"} · ${loops} loops`;
  }
  if (kind === "recent") {
    const elapsed = Math.max(0, Date.now() - value * 1000);
    const minutes = Math.floor(elapsed / 60_000);
    if (minutes < 1) return "just now";
    if (minutes < 60) return `${minutes}m ago`;
    const hours = Math.floor(minutes / 60);
    if (hours < 24) return `${hours}h ago`;
    return `${Math.floor(hours / 24)}d ago`;
  }
  const unit = definition.countUnit ?? "event";
  return `${value} ${unit}${value === 1 ? "" : "s"}`;
}
