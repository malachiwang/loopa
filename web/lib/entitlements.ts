import { db } from "./db";

export const TRIAL_DAYS = 14;
export const FREE_OWNED_CLUB_LIMIT = 1;
export const FREE_CLUB_MEMBER_LIMIT = 10;
export const CLUB_PLUS_MEMBER_LIMIT = 100;

export type UserPlan = "free" | "plus_trial" | "plus";
export type ClubPlan = "free" | "club_plus_trial" | "club_plus";

export type UserEntitlement =
  | "widget"
  | "basic_profile"
  | "basic_leaderboards"
  | "basic_clubs"
  | "spotify_connection"
  | "privacy_controls"
  | "advanced_for_you"
  | "full_weekly_recap"
  | "long_history"
  | "profile_cosmetics"
  | "advanced_identity"
  | "multiple_owned_clubs";

export type ClubEntitlement =
  | "basic_club"
  | "basic_club_boards"
  | "single_invite"
  | "advanced_club_boards"
  | "multiple_invites"
  | "club_recap"
  | "custom_club_identity"
  | "large_club";

export interface UserEntitlements {
  user_id: number;
  current_plan: UserPlan;
  trial_started_at: string | null;
  trial_ends_at: string | null;
  trial_consumed_at: string | null;
  plus_started_at: string | null;
  plus_ends_at: string | null;
  updated_at: string;
  trial_days_remaining: number;
  trial_available: boolean;
  trial_ended: boolean;
  plus_active: boolean;
}

export interface ClubEntitlements {
  club_id: number;
  current_plan: ClubPlan;
  trial_started_at: string | null;
  trial_ends_at: string | null;
  trial_consumed_at: string | null;
  club_plus_started_at: string | null;
  club_plus_ends_at: string | null;
  updated_at: string;
  trial_days_remaining: number;
  trial_available: boolean;
  trial_ended: boolean;
  club_plus_active: boolean;
}

type UserEntitlementRow = Omit<UserEntitlements, "trial_days_remaining" | "trial_available" | "trial_ended" | "plus_active">;
type ClubEntitlementRow = Omit<ClubEntitlements, "trial_days_remaining" | "trial_available" | "trial_ended" | "club_plus_active">;

export class EntitlementError extends Error {
  constructor(message: string, readonly status = 400) {
    super(message);
  }
}

const FREE_USER_FEATURES = new Set<UserEntitlement>([
  "widget", "basic_profile", "basic_leaderboards", "basic_clubs", "spotify_connection", "privacy_controls",
]);
const PLUS_USER_FEATURES = new Set<UserEntitlement>([
  ...FREE_USER_FEATURES,
  "advanced_for_you", "full_weekly_recap", "long_history", "profile_cosmetics", "advanced_identity", "multiple_owned_clubs",
]);
const FREE_CLUB_FEATURES = new Set<ClubEntitlement>(["basic_club", "basic_club_boards", "single_invite"]);
const PLUS_CLUB_FEATURES = new Set<ClubEntitlement>([
  ...FREE_CLUB_FEATURES,
  "advanced_club_boards", "multiple_invites", "club_recap", "custom_club_identity", "large_club",
]);

function nowISO(now = new Date()): string {
  return now.toISOString();
}

export function getTrialDaysRemaining(end: string | null, now = new Date()): number {
  if (!end) return 0;
  return Math.max(0, Math.ceil((Date.parse(end) - now.getTime()) / 86_400_000));
}

function ensureUserRow(userId: number, now = new Date()) {
  db().prepare(
    "INSERT OR IGNORE INTO user_entitlements (user_id, current_plan, updated_at) VALUES (?, 'free', ?)"
  ).run(userId, nowISO(now));
}

function ensureClubRow(clubId: number, now = new Date()) {
  db().prepare(
    "INSERT OR IGNORE INTO club_entitlements (club_id, current_plan, updated_at) VALUES (?, 'free', ?)"
  ).run(clubId, nowISO(now));
}

function normalizeExpiredUser(row: UserEntitlementRow, now = new Date()): UserEntitlementRow {
  const trialExpired = row.current_plan === "plus_trial" && row.trial_ends_at != null && Date.parse(row.trial_ends_at) <= now.getTime();
  const paidExpired = row.current_plan === "plus" && row.plus_ends_at != null && Date.parse(row.plus_ends_at) <= now.getTime();
  if (!trialExpired && !paidExpired) return row;
  db().prepare("UPDATE user_entitlements SET current_plan = 'free', updated_at = ? WHERE user_id = ?").run(nowISO(now), row.user_id);
  return { ...row, current_plan: "free", updated_at: nowISO(now) };
}

function normalizeExpiredClub(row: ClubEntitlementRow, now = new Date()): ClubEntitlementRow {
  const trialExpired = row.current_plan === "club_plus_trial" && row.trial_ends_at != null && Date.parse(row.trial_ends_at) <= now.getTime();
  const paidExpired = row.current_plan === "club_plus" && row.club_plus_ends_at != null && Date.parse(row.club_plus_ends_at) <= now.getTime();
  if (!trialExpired && !paidExpired) return row;
  db().prepare("UPDATE club_entitlements SET current_plan = 'free', updated_at = ? WHERE club_id = ?").run(nowISO(now), row.club_id);
  return { ...row, current_plan: "free", updated_at: nowISO(now) };
}

export function getUserEntitlements(userId: number, now = new Date()): UserEntitlements {
  ensureUserRow(userId, now);
  const stored = db().prepare("SELECT * FROM user_entitlements WHERE user_id = ?").get(userId) as unknown as UserEntitlementRow;
  const row = normalizeExpiredUser(stored, now);
  const plusActive = row.current_plan === "plus_trial" || row.current_plan === "plus";
  return {
    ...row,
    trial_days_remaining: row.current_plan === "plus_trial" ? getTrialDaysRemaining(row.trial_ends_at, now) : 0,
    trial_available: row.current_plan === "free" && row.trial_consumed_at == null,
    trial_ended: row.current_plan === "free" && row.trial_consumed_at != null,
    plus_active: plusActive,
  };
}

export function getClubEntitlements(clubId: number, now = new Date()): ClubEntitlements {
  ensureClubRow(clubId, now);
  const stored = db().prepare("SELECT * FROM club_entitlements WHERE club_id = ?").get(clubId) as unknown as ClubEntitlementRow;
  const row = normalizeExpiredClub(stored, now);
  const active = row.current_plan === "club_plus_trial" || row.current_plan === "club_plus";
  return {
    ...row,
    trial_days_remaining: row.current_plan === "club_plus_trial" ? getTrialDaysRemaining(row.trial_ends_at, now) : 0,
    trial_available: row.current_plan === "free" && row.trial_consumed_at == null,
    trial_ended: row.current_plan === "free" && row.trial_consumed_at != null,
    club_plus_active: active,
  };
}

export function canStartPlusTrial(userId: number): boolean {
  return getUserEntitlements(userId).trial_available;
}

export function canStartClubPlusTrial(clubId: number, userId: number): boolean {
  const role = db().prepare("SELECT role FROM club_members WHERE club_id = ? AND user_id = ?").get(clubId, userId) as { role: string } | undefined;
  return (role?.role === "owner" || role?.role === "admin") && getClubEntitlements(clubId).trial_available;
}

export function startPlusTrial(userId: number, now = new Date()): UserEntitlements {
  const handle = db();
  handle.exec("BEGIN IMMEDIATE");
  try {
    ensureUserRow(userId, now);
    const row = normalizeExpiredUser(handle.prepare("SELECT * FROM user_entitlements WHERE user_id = ?").get(userId) as unknown as UserEntitlementRow, now);
    if (row.current_plan === "plus_trial") throw new EntitlementError(`You’re already on Plus trial. ${getTrialDaysRemaining(row.trial_ends_at, now)} days left.`, 409);
    if (row.current_plan === "plus") throw new EntitlementError("Plus is already active.", 409);
    if (row.trial_consumed_at) throw new EntitlementError("Your Plus trial has already been used.", 409);
    const started = nowISO(now);
    const ends = new Date(now.getTime() + TRIAL_DAYS * 86_400_000).toISOString();
    handle.prepare(
      `UPDATE user_entitlements SET current_plan = 'plus_trial', trial_started_at = ?, trial_ends_at = ?,
       trial_consumed_at = ?, updated_at = ? WHERE user_id = ?`
    ).run(started, ends, started, started, userId);
    handle.exec("COMMIT");
    return getUserEntitlements(userId, now);
  } catch (error) {
    handle.exec("ROLLBACK");
    throw error;
  }
}

export function startClubPlusTrial(clubId: number, userId: number, now = new Date()): ClubEntitlements {
  const handle = db();
  handle.exec("BEGIN IMMEDIATE");
  try {
    const role = handle.prepare("SELECT role FROM club_members WHERE club_id = ? AND user_id = ?").get(clubId, userId) as { role: string } | undefined;
    if (role?.role !== "owner" && role?.role !== "admin") throw new EntitlementError("Only club owners and admins can start this trial.", 403);
    ensureClubRow(clubId, now);
    const row = normalizeExpiredClub(handle.prepare("SELECT * FROM club_entitlements WHERE club_id = ?").get(clubId) as unknown as ClubEntitlementRow, now);
    if (row.current_plan === "club_plus_trial") throw new EntitlementError(`This club is already on Club Plus trial. ${getTrialDaysRemaining(row.trial_ends_at, now)} days left.`, 409);
    if (row.current_plan === "club_plus") throw new EntitlementError("Club Plus is already active.", 409);
    if (row.trial_consumed_at) throw new EntitlementError("This club has already used its Club Plus trial.", 409);
    const started = nowISO(now);
    const ends = new Date(now.getTime() + TRIAL_DAYS * 86_400_000).toISOString();
    handle.prepare(
      `UPDATE club_entitlements SET current_plan = 'club_plus_trial', trial_started_at = ?, trial_ends_at = ?,
       trial_consumed_at = ?, updated_at = ? WHERE club_id = ?`
    ).run(started, ends, started, started, clubId);
    handle.exec("COMMIT");
    return getClubEntitlements(clubId, now);
  } catch (error) {
    handle.exec("ROLLBACK");
    throw error;
  }
}

export function hasPlus(userId: number): boolean {
  return getUserEntitlements(userId).plus_active;
}

export function hasClubPlus(clubId: number): boolean {
  return getClubEntitlements(clubId).club_plus_active;
}

export function userHasEntitlement(userId: number, entitlement: UserEntitlement): boolean {
  return (hasPlus(userId) ? PLUS_USER_FEATURES : FREE_USER_FEATURES).has(entitlement);
}

export function clubHasEntitlement(clubId: number, entitlement: ClubEntitlement): boolean {
  return (hasClubPlus(clubId) ? PLUS_CLUB_FEATURES : FREE_CLUB_FEATURES).has(entitlement);
}

export function requireEntitlement(userId: number, entitlement: UserEntitlement) {
  if (!userHasEntitlement(userId, entitlement)) throw new EntitlementError("Plus is required for this feature.", 403);
}

export function requireClubEntitlement(clubId: number, entitlement: ClubEntitlement) {
  if (!clubHasEntitlement(clubId, entitlement)) throw new EntitlementError("Club Plus is required for this feature.", 403);
}

export function getUpgradePromptEligibility(userId: number): { eligible: boolean; reason: "available" | "active" | "consumed" } {
  const value = getUserEntitlements(userId);
  if (value.plus_active) return { eligible: false, reason: "active" };
  if (!value.trial_available) return { eligible: false, reason: "consumed" };
  return { eligible: true, reason: "available" };
}
