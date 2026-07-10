import { NextResponse } from "next/server";
import {
  evaluateBadges,
  KNOWN_EVENT_TYPES,
  KNOWN_IDLE_CATEGORIES,
  KNOWN_SOURCES,
  mergeStats,
  recordEvents,
  userByToken,
  type IncomingEvent,
} from "../../../lib/db";
import { bearerToken } from "../../../lib/auth";

// Accepts the desktop app's minimal payload: events (id, source, event name,
// event type, timestamp, optional idle/duration/model/alias) plus lifetime
// counters. Idempotent: event IDs dedupe, stats MAX-merge. Nothing else is
// accepted — no code, prompts, paths, or file contents have a field to
// arrive in.
const MAX_EVENTS_PER_SYNC = 500;
const EVENT_ID_PATTERN = /^[a-zA-Z0-9-]{8,64}$/;
const FUTURE_TOLERANCE_MS = 10 * 60 * 1000;
const MAX_IDLE_SECONDS = 4 * 3600; // matches the app's per-window sanity cap

export async function POST(req: Request) {
  const token = bearerToken(req);
  const user = token ? userByToken(token) : null;
  if (!user) {
    return NextResponse.json({ error: "Invalid or missing token" }, { status: 401 });
  }

  let body: {
    events?: unknown;
    stats?: Record<string, unknown>;
  };
  try {
    body = await req.json();
  } catch {
    return NextResponse.json({ error: "Expected JSON body" }, { status: 400 });
  }

  const rawEvents = Array.isArray(body.events) ? body.events : [];
  if (rawEvents.length > MAX_EVENTS_PER_SYNC) {
    return NextResponse.json({ error: `Too many events; max ${MAX_EVENTS_PER_SYNC} per sync` }, { status: 400 });
  }

  const events: IncomingEvent[] = [];
  for (const raw of rawEvents) {
    const e = raw as Record<string, unknown>;
    const eventId = typeof e.event_id === "string" ? e.event_id : "";
    const occurredAt = typeof e.occurred_at === "string" ? e.occurred_at : "";
    const parsed = Date.parse(occurredAt);
    if (!EVENT_ID_PATTERN.test(eventId) || Number.isNaN(parsed) || parsed > Date.now() + FUTURE_TOLERANCE_MS) {
      continue; // silently drop malformed/impossible events; goofy tracker, not a court record
    }
    const source = typeof e.source === "string" && KNOWN_SOURCES.includes(e.source) ? e.source : "unknown";
    const eventType = typeof e.event_type === "string" && KNOWN_EVENT_TYPES.includes(e.event_type) ? e.event_type : "completion";
    const idleCategory =
      typeof e.idle_category === "string" && KNOWN_IDLE_CATEGORIES.includes(e.idle_category) ? e.idle_category : null;
    const clampSeconds = (v: unknown) => {
      const n = Number(v);
      return Number.isFinite(n) && n >= 0 ? Math.min(Math.round(n), MAX_IDLE_SECONDS) : null;
    };
    events.push({
      event_id: eventId.toLowerCase(),
      source,
      event_name: (typeof e.event_name === "string" ? e.event_name : "unknown").slice(0, 64),
      event_type: eventType,
      occurred_at: new Date(parsed).toISOString(),
      model_name: typeof e.model_name === "string" ? e.model_name.slice(0, 64) : null,
      project_alias: typeof e.project_alias === "string" ? e.project_alias.slice(0, 64) : null,
      idle_category: idleCategory,
      idle_seconds: idleCategory ? clampSeconds(e.idle_seconds) : null,
      duration_seconds: clampSeconds(e.duration_seconds),
    });
  }

  const { accepted, duplicates } = recordEvents(user.id, events);

  const stats = body.stats ?? {};
  mergeStats(user.id, {
    victory_noise_seconds: Number(stats.victory_noise_seconds),
    loops_finished: Number(stats.loops_finished),
    permission_idle_seconds: Number(stats.permission_idle_seconds),
    post_ticket_idle_seconds: Number(stats.post_ticket_idle_seconds),
    permission_prompts: Number(stats.permission_prompts),
  });

  // Fresh data may unlock badges; awarding is idempotent.
  const newBadges = evaluateBadges(user);

  return NextResponse.json({ accepted, duplicates, new_badges: newBadges });
}
