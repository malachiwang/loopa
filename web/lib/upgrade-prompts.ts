import { db } from "./db";
import { getClubEntitlements, getUpgradePromptEligibility } from "./entitlements";

export type UpgradeSurface = "dashboard" | "leaderboard" | "profile" | "club" | "recap";
export type UpgradeTarget = "plus" | "club_plus";

export interface UpgradePrompt {
  id: string;
  surface: UpgradeSurface;
  title: string;
  body: string;
  ctaLabel: string;
  target: UpgradeTarget;
  priority: number;
  cooldownDays: number;
  dismissible: boolean;
  clubSlug?: string;
}

const USER_PROMPTS: Record<Exclude<UpgradeSurface, "club">, Omit<UpgradePrompt, "id">> = {
  dashboard: {
    surface: "dashboard",
    title: "Your first loops are in.",
    body: "Try Plus free for 14 days to unlock full recaps, deeper For You boards, and profile chaos. No card needed.",
    ctaLabel: "Try Plus free",
    target: "plus",
    priority: 70,
    cooldownDays: 30,
    dismissible: true,
  },
  leaderboard: {
    surface: "leaderboard",
    title: "The board has noticed you.",
    body: "Plus unlocks deeper near-you rankings and the full weekly damage report. No card needed for the 14-day trial.",
    ctaLabel: "Try Plus free",
    target: "plus",
    priority: 60,
    cooldownDays: 30,
    dismissible: true,
  },
  profile: {
    surface: "profile",
    title: "Make the damage look intentional.",
    body: "Plus will unlock profile cosmetics, advanced identity, and recap cards as they arrive.",
    ctaLabel: "See Plus",
    target: "plus",
    priority: 30,
    cooldownDays: 30,
    dismissible: true,
  },
  recap: {
    surface: "recap",
    title: "Your weekly damage report is ready.",
    body: "Try Plus free for 14 days to open the full recap. No card needed.",
    ctaLabel: "Start trial and open recap",
    target: "plus",
    priority: 90,
    cooldownDays: 30,
    dismissible: true,
  },
};

function completionCount(userId: number): number {
  const row = db().prepare("SELECT COUNT(*) AS n FROM events WHERE user_id = ? AND event_type = 'completion'").get(userId) as unknown as { n: number };
  return Number(row.n);
}

function coolingDown(userId: number, promptId: string, cooldownDays: number): boolean {
  const row = db().prepare("SELECT dismissed_at FROM upgrade_prompt_events WHERE user_id = ? AND prompt_id = ?").get(userId, promptId) as { dismissed_at: string | null } | undefined;
  if (!row?.dismissed_at) return false;
  return Date.parse(row.dismissed_at) > Date.now() - cooldownDays * 86_400_000;
}

export function getUserUpgradePrompt(userId: number, surface: Exclude<UpgradeSurface, "club">): UpgradePrompt | null {
  if (completionCount(userId) < 5) return null;
  if (!getUpgradePromptEligibility(userId).eligible) return null;
  const prompt = USER_PROMPTS[surface];
  const id = `${surface}-plus-v1`;
  if (coolingDown(userId, id, prompt.cooldownDays)) return null;
  return { id, ...prompt };
}

export function getClubUpgradePrompt(clubId: number, slug: string, userId: number, memberCount: number): UpgradePrompt | null {
  if (memberCount < 3) return null;
  const role = db().prepare("SELECT role FROM club_members WHERE club_id = ? AND user_id = ?").get(clubId, userId) as { role: string } | undefined;
  if (role?.role !== "owner" && role?.role !== "admin") return null;
  const plan = getClubEntitlements(clubId);
  if (!plan.trial_available || plan.club_plus_active) return null;
  const id = `club-alive-v1:${clubId}`;
  const prompt: UpgradePrompt = {
    id,
    surface: "club",
    title: "This club is alive.",
    body: "Try Club Plus for deeper private rankings, bigger clubs, group recaps, and custom identity. No manager nonsense.",
    ctaLabel: "Try Club Plus free",
    target: "club_plus",
    priority: 80,
    cooldownDays: 30,
    dismissible: true,
    clubSlug: slug,
  };
  return coolingDown(userId, id, prompt.cooldownDays) ? null : prompt;
}

export function markUpgradePromptSeen(userId: number, promptId: string) {
  db().prepare(
    "INSERT OR IGNORE INTO upgrade_prompt_events (user_id, prompt_id, seen_at) VALUES (?, ?, ?)"
  ).run(userId, promptId.slice(0, 120), new Date().toISOString());
}

export function dismissUpgradePrompt(userId: number, promptId: string) {
  markUpgradePromptSeen(userId, promptId);
  db().prepare("UPDATE upgrade_prompt_events SET dismissed_at = ? WHERE user_id = ? AND prompt_id = ?")
    .run(new Date().toISOString(), userId, promptId.slice(0, 120));
}

export function convertUpgradePrompt(userId: number, promptId: string) {
  markUpgradePromptSeen(userId, promptId);
  db().prepare("UPDATE upgrade_prompt_events SET converted_at = ? WHERE user_id = ? AND prompt_id = ?")
    .run(new Date().toISOString(), userId, promptId.slice(0, 120));
}
