// Loopa's personality layer: engineer ratings, archetypes, and badges.
//
// Everything here is fake-serious by design. The formulas are deliberately
// simple, documented inline, and derived only from stats Loopa already has.
// When data is missing the grade is "?" (Unknown) — nothing is invented.
// None of this is a performance review; see the disclaimer constant below.
import type { ProfileStats, WeeklyStats } from "./db";

export const RATINGS_DISCLAIMER =
  "Ratings are fake-serious and based on Loopa stats. Please do not use this for hiring, firing, or proving anything to your manager.";

// MARK: grades

export interface RatingLine {
  key: string;
  label: string;
  grade: string; // S/A/B/C/D or "?" when data is missing
  note?: string;
}

export interface Ratings {
  level: number;
  chaosIndex: number;
  lines: RatingLine[];
}

function pick(value: number, thresholds: [number, string][], fallback: string): string {
  for (const [min, grade] of thresholds) {
    if (value >= min) return grade;
  }
  return fallback;
}

export function computeRatings(s: ProfileStats): Ratings {
  const avgReflex = s.avg_permission_response_seconds;
  const avgPostIdlePerTicket = s.tickets_completed > 0 ? s.post_ticket_idle_seconds / s.tickets_completed : null;
  const noisePerTicket = s.tickets_completed > 0 ? s.victory_noise_seconds / s.tickets_completed : null;
  const toolCount = Object.values(s.source_counts).filter((n) => n >= 3).length;

  // Level: sqrt of tickets plus streak. Grows fast early, slows down, like
  // every RPG ever. Purely decorative.
  const level = Math.floor(Math.sqrt(s.tickets_completed)) + s.current_streak_days;

  // Chaos Index 0–100: loops, noise, idle, and night activity, mashed
  // together with weights chosen by vibes and clamped at 100.
  const chaosIndex = Math.min(
    100,
    Math.round(
      s.loops_finished * 0.15 +
        (s.victory_noise_seconds / 60) * 0.3 +
        (s.post_ticket_idle_seconds / 60) * 0.4 +
        s.night_completions * 2
    )
  );

  const lines: RatingLine[] = [
    {
      key: "completion",
      label: "Completion Rate",
      // Raw ticket volume. S at 200 because someone will get there.
      grade: pick(s.tickets_completed, [[200, "S"], [75, "A"], [25, "B"], [5, "C"]], s.tickets_completed > 0 ? "D" : "?"),
    },
    {
      key: "reflex",
      label: "Permission Reflex",
      // Inverse of average permission response. Lower is better.
      grade:
        avgReflex == null
          ? "?"
          : avgReflex <= 15 ? "S" : avgReflex <= 60 ? "A" : avgReflex <= 180 ? "B" : avgReflex <= 600 ? "C" : "D",
      note: avgReflex == null ? "no permission prompts yet" : undefined,
    },
    {
      key: "endurance",
      label: "Loop Endurance",
      grade: pick(s.loops_finished, [[500, "S"], [200, "A"], [75, "B"], [20, "C"]], s.loops_finished > 0 ? "D" : "?"),
    },
    {
      key: "goblin",
      label: "Idle Goblin Risk",
      // Higher grade = more goblin. Average post-ticket idle per completion.
      grade:
        avgPostIdlePerTicket == null
          ? "?"
          : avgPostIdlePerTicket >= 600 ? "S" : avgPostIdlePerTicket >= 300 ? "A" : avgPostIdlePerTicket >= 120 ? "B" : avgPostIdlePerTicket >= 30 ? "C" : "D",
      note: avgPostIdlePerTicket == null ? "not enough data" : "higher is more goblin",
    },
    {
      key: "diversity",
      label: "Tool Diversity",
      // Tools with at least 3 completions each.
      grade: toolCount >= 4 ? "S" : toolCount === 3 ? "A" : toolCount === 2 ? "B" : toolCount === 1 ? "C" : "?",
      note: toolCount === 0 ? "not enough data" : undefined,
    },
    {
      key: "trust",
      label: "Automation Trust",
      // Would be the permission accept rate — Loopa can't detect accepts vs
      // denies yet, so this stays honestly Unknown.
      grade: "?",
      note: "accept/deny not detectable yet",
    },
    {
      key: "review",
      label: "Review Discipline",
      // Loopa has no idea whether you read the diff. Refuses to guess.
      grade: "?",
      note: "Loopa cannot see your reviews. Suspicious.",
    },
  ];

  // Silent Assassin bonus line only when it means something.
  if (noisePerTicket != null && s.tickets_completed >= 10) {
    lines.splice(4, 0, {
      key: "stealth",
      label: "Stealth (noise/ticket)",
      grade: noisePerTicket <= 10 ? "S" : noisePerTicket <= 30 ? "A" : noisePerTicket <= 120 ? "B" : noisePerTicket <= 600 ? "C" : "D",
    });
  }

  return { level, chaosIndex, lines };
}

// MARK: archetypes

export interface Archetype {
  name: string;
  blurb: string;
}

/// First matching rule wins; ordered from most specific/spicy to default.
/// "Night" uses UTC hours 06:00–12:00, which is roughly 2 AM in US timezones.
/// Precision is not the point; the roast is the point.
export function computeArchetype(s: ProfileStats): Archetype {
  const avgReflex = s.avg_permission_response_seconds;
  const avgPostIdlePerTicket = s.tickets_completed > 0 ? s.post_ticket_idle_seconds / s.tickets_completed : 0;
  const noisePerTicket = s.tickets_completed > 0 ? s.victory_noise_seconds / s.tickets_completed : 0;
  const toolCount = Object.values(s.source_counts).filter((n) => n >= 3).length;
  const nightRatio = s.tickets_completed > 0 ? s.night_completions / s.tickets_completed : 0;
  const { chaosIndex } = computeRatings(s);

  if (s.tickets_completed < 3) {
    return { name: "Uncalibrated Gremlin", blurb: "Not enough data to judge you yet. Enjoy it while it lasts." };
  }
  if (nightRatio >= 0.3 && s.tickets_completed >= 5) {
    return { name: "Night Shift Gremlin", blurb: "A meaningful fraction of your tickets close when reasonable people are asleep." };
  }
  if (s.permission_prompts >= 10 && avgReflex != null && avgReflex >= 120) {
    return { name: "Permission Goblin", blurb: "The agents wait for you. And wait. And wait." };
  }
  if (avgPostIdlePerTicket >= 300 && s.tickets_completed >= 5) {
    return { name: "The Human Bottleneck", blurb: "The machines finish. You... get to it eventually." };
  }
  if (s.loops_finished >= 150) {
    return { name: "Loop Monk", blurb: "You have transcended the need to press stop." };
  }
  if (chaosIndex >= 70) {
    return { name: "Chaos Engineer", blurb: "Loops, noise, idle — a balanced portfolio of mayhem." };
  }
  if (noisePerTicket < 30 && s.tickets_completed >= 10) {
    return { name: "Silent Assassin", blurb: "Tickets fall. Barely a sound. Efficient. Slightly unnerving." };
  }
  if (toolCount >= 3) {
    return { name: "Agent Polyglot", blurb: "Fluent in at least three flavors of robot." };
  }
  if (s.tickets_completed >= 25 && (avgReflex == null || avgReflex < 60)) {
    return { name: "Agent Wrangler", blurb: "High throughput, quick on the permission draw. The agents respect you." };
  }
  return { name: "Completion Goblin", blurb: "Tickets get done. The music plays. The system works." };
}

// MARK: badges

export interface BadgeDef {
  key: string;
  name: string;
  description: string;
}

export interface BadgeContext {
  stats: ProfileStats;
  weekly: WeeklyStats;
  totalEvents: number;
  maxTicketsInOneDay: number;
  maxSourcesInOneWeek: number;
  hasReflexDay: boolean; // a day with 5+ permission responses averaging ≤15s
  friendCount: number;
}

/// Non-repeatable badges, all derived from data Loopa actually has.
/// Deliberately absent (data doesn't exist server-side, so never awarded):
/// The Rickroll Incident (track identity isn't synced) and False Productivity
/// (agent runtime isn't measured).
export const BADGE_DEFS: (BadgeDef & { check: (ctx: BadgeContext) => boolean })[] = [
  { key: "gremlin_awakens", name: "Gremlin Awakens", description: "First synced event. It begins.",
    check: (c) => c.totalEvents >= 1 },
  { key: "first_loop", name: "First Loop", description: "First completion. The music played.",
    check: (c) => c.stats.tickets_completed >= 1 },
  { key: "loop_prisoner", name: "Loop Prisoner", description: "Endured 10 loops. They kept coming.",
    check: (c) => c.stats.loops_finished >= 10 },
  { key: "actually_working", name: "Actually Working", description: "25 tickets in a single day. Suspiciously productive.",
    check: (c) => c.maxTicketsInOneDay >= 25 },
  { key: "permission_goblin", name: "Permission Goblin", description: "Responded to 25 permission prompts. They keep asking; you keep answering.",
    check: (c) => c.stats.permission_prompts >= 25 },
  { key: "silent_assassin", name: "Silent Assassin", description: "10+ tickets with under 30s of victory noise each.",
    check: (c) => c.stats.tickets_completed >= 10 && c.stats.victory_noise_seconds / c.stats.tickets_completed < 30 },
  { key: "night_shift", name: "Night Shift", description: "Closed a ticket after 2 AM (give or take a timezone).",
    check: (c) => c.stats.night_completions >= 1 },
  { key: "agent_polyglot", name: "Agent Polyglot", description: "Three coding agents in one week.",
    check: (c) => c.maxSourcesInOneWeek >= 3 },
  { key: "touch_grass", name: "Touch Grass", description: "7-day streak. This badge is an intervention.",
    check: (c) => c.stats.current_streak_days >= 7 },
  { key: "human_bottleneck", name: "The Human Bottleneck", description: "2+ hours of post-ticket idle. The machines filed a complaint.",
    check: (c) => c.stats.post_ticket_idle_seconds >= 7200 },
  { key: "reflex_arc", name: "Reflex Arc", description: "A day of sub-15-second permission responses. Twitchy.",
    check: (c) => c.hasReflexDay },
  { key: "social_looper", name: "Social Looper", description: "Added a friend. The leaderboard is now personal.",
    check: (c) => c.friendCount >= 1 },
];

export const BADGE_BY_KEY: Record<string, BadgeDef> = Object.fromEntries(
  BADGE_DEFS.map((b) => [b.key, { key: b.key, name: b.name, description: b.description }])
);
