import { NextResponse } from "next/server";
import { KNOWN_SOURCES, mergeStats, recordEvents, userByToken, type IncomingEvent } from "../../../lib/db";
import { bearerToken } from "../../../lib/auth";

// Accepts the desktop app's minimal payload: completion events (id, source,
// event name, timestamp, optional alias) plus two lifetime counters.
// Idempotent: event IDs dedupe, stats MAX-merge. Nothing else is accepted —
// no code, prompts, paths, or file contents have a field to arrive in.
const MAX_EVENTS_PER_SYNC = 500;
const EVENT_ID_PATTERN = /^[a-zA-Z0-9-]{8,64}$/;
const FUTURE_TOLERANCE_MS = 10 * 60 * 1000;

export async function POST(req: Request) {
  const token = bearerToken(req);
  const user = token ? userByToken(token) : null;
  if (!user) {
    return NextResponse.json({ error: "Invalid or missing token" }, { status: 401 });
  }

  let body: { events?: unknown; stats?: { victory_noise_seconds?: unknown; loops_finished?: unknown } };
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
    if (
      !EVENT_ID_PATTERN.test(eventId) ||
      Number.isNaN(parsed) ||
      parsed > Date.now() + FUTURE_TOLERANCE_MS
    ) {
      continue; // silently drop malformed/impossible events; goofy tracker, not a court record
    }
    const source = typeof e.source === "string" && KNOWN_SOURCES.includes(e.source) ? e.source : "unknown";
    const eventName = (typeof e.event_name === "string" ? e.event_name : "unknown").slice(0, 64);
    const alias = typeof e.project_alias === "string" ? e.project_alias.slice(0, 64) : null;
    events.push({
      event_id: eventId.toLowerCase(),
      source,
      event_name: eventName,
      occurred_at: new Date(parsed).toISOString(),
      project_alias: alias,
    });
  }

  const { accepted, duplicates } = recordEvents(user.id, events);

  const noise = Number(body.stats?.victory_noise_seconds);
  const loops = Number(body.stats?.loops_finished);
  if (Number.isFinite(noise) || Number.isFinite(loops)) {
    mergeStats(user.id, Number.isFinite(noise) ? noise : 0, Number.isFinite(loops) ? loops : 0);
  }

  return NextResponse.json({ accepted, duplicates });
}
