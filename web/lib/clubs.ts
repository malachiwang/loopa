import crypto from "node:crypto";
import { db, type User } from "./db";
import {
  CLUB_PLUS_MEMBER_LIMIT,
  FREE_CLUB_MEMBER_LIMIT,
  FREE_OWNED_CLUB_LIMIT,
  clubHasEntitlement,
  userHasEntitlement,
} from "./entitlements";

export type ClubRole = "owner" | "admin" | "member";

export interface Club {
  id: number;
  slug: string;
  name: string;
  description: string | null;
  visibility: "private";
  created_by_user_id: number;
  created_at: string;
  updated_at: string;
}

export interface ClubMembership {
  club_id: number;
  user_id: number;
  role: ClubRole;
  joined_at: string;
}

export interface ClubMember extends ClubMembership {
  username: string;
  display_name: string | null;
  avatar_ext: string | null;
  visibility: string;
  on_leaderboards: number;
  on_chaos_boards: number;
}

export interface ClubListItem extends Club {
  role: ClubRole;
  member_count: number;
}

export interface ClubInviteSummary {
  id: number;
  created_at: string;
  expires_at: string | null;
  max_uses: number | null;
  use_count: number;
}

export class ClubError extends Error {
  constructor(message: string, readonly status = 400) {
    super(message);
  }
}

const RESERVED_SLUGS = new Set(["new", "join", "settings", "api", "admin", "me"]);
const SLUG_PATTERN = /^[a-z0-9]+(?:-[a-z0-9]+)*$/;

export function slugifyClub(value: string): string {
  return value
    .toLowerCase()
    .normalize("NFKD")
    .replace(/[\u0300-\u036f]/g, "")
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "")
    .slice(0, 48)
    .replace(/-+$/g, "");
}

function validatedClubInput(input: { name?: unknown; description?: unknown; slug?: unknown }) {
  const name = typeof input.name === "string" ? input.name.trim() : "";
  const description = typeof input.description === "string" ? input.description.trim() : "";
  const requestedSlug = typeof input.slug === "string" ? input.slug.trim() : "";
  const baseSlug = slugifyClub(requestedSlug || name);
  if (name.length < 2 || name.length > 60) throw new ClubError("Club name must be 2–60 characters.");
  if (description.length > 280) throw new ClubError("Description must be 280 characters or fewer.");
  if (baseSlug.length < 2 || !SLUG_PATTERN.test(baseSlug) || RESERVED_SLUGS.has(baseSlug)) {
    throw new ClubError("Choose a URL slug with letters, numbers, and hyphens.");
  }
  return { name, description: description || null, baseSlug };
}

function uniqueSlug(base: string): string {
  let candidate = base;
  for (let suffix = 2; suffix < 10_000; suffix += 1) {
    const exists = db().prepare("SELECT 1 FROM clubs WHERE slug = ?").get(candidate);
    if (!exists) return candidate;
    const tail = `-${suffix}`;
    candidate = `${base.slice(0, 48 - tail.length)}${tail}`;
  }
  throw new ClubError("Could not create a unique club URL.", 409);
}

export function createClub(userId: number, input: { name?: unknown; description?: unknown; slug?: unknown }): Club {
  const owned = db().prepare("SELECT COUNT(*) AS n FROM club_members WHERE user_id = ? AND role = 'owner'").get(userId) as unknown as { n: number };
  if (!userHasEntitlement(userId, "multiple_owned_clubs") && Number(owned.n) >= FREE_OWNED_CLUB_LIMIT) {
    throw new ClubError("Free accounts can own one club. Plus unlocks more owned clubs; existing clubs are never removed.", 403);
  }
  const clean = validatedClubInput(input);
  const slug = uniqueSlug(clean.baseSlug);
  const now = new Date().toISOString();
  const handle = db();
  handle.exec("BEGIN IMMEDIATE");
  try {
    const inserted = handle.prepare(
      `INSERT INTO clubs (slug, name, description, visibility, created_by_user_id, created_at, updated_at)
       VALUES (?, ?, ?, 'private', ?, ?, ?)`
    ).run(slug, clean.name, clean.description, userId, now, now);
    const clubId = Number(inserted.lastInsertRowid);
    handle.prepare(
      "INSERT INTO club_members (club_id, user_id, role, joined_at) VALUES (?, ?, 'owner', ?)"
    ).run(clubId, userId, now);
    handle.exec("COMMIT");
    return clubBySlug(slug)!;
  } catch (error) {
    handle.exec("ROLLBACK");
    throw error;
  }
}

export function clubsForUser(userId: number): ClubListItem[] {
  return db().prepare(
    `SELECT c.*, cm.role, COUNT(all_members.id) AS member_count
     FROM club_members cm
     JOIN clubs c ON c.id = cm.club_id
     JOIN club_members all_members ON all_members.club_id = c.id
     WHERE cm.user_id = ?
     GROUP BY c.id, cm.role
     ORDER BY c.updated_at DESC, c.name ASC`
  ).all(userId) as unknown as ClubListItem[];
}

export function clubBySlug(slug: string): Club | null {
  return (db().prepare("SELECT * FROM clubs WHERE slug = ?").get(slug) as unknown as Club | undefined) ?? null;
}

export function membershipFor(clubId: number, userId: number): ClubMembership | null {
  return (db().prepare(
    "SELECT club_id, user_id, role, joined_at FROM club_members WHERE club_id = ? AND user_id = ?"
  ).get(clubId, userId) as unknown as ClubMembership | undefined) ?? null;
}

export function requireClubMember(slug: string, userId: number): { club: Club; membership: ClubMembership } {
  const club = clubBySlug(slug);
  if (!club) throw new ClubError("Club not found.", 404);
  const membership = membershipFor(club.id, userId);
  if (!membership) throw new ClubError("This private club is visible only to its members.", 403);
  return { club, membership };
}

function requireManager(slug: string, userId: number) {
  const result = requireClubMember(slug, userId);
  if (result.membership.role !== "owner" && result.membership.role !== "admin") {
    throw new ClubError("Only club owners and admins can do that.", 403);
  }
  return result;
}

export function membersOfClub(clubId: number): ClubMember[] {
  return db().prepare(
    `SELECT cm.club_id, cm.user_id, cm.role, cm.joined_at,
            u.username, u.display_name, u.avatar_ext, u.visibility,
            u.on_leaderboards, u.on_chaos_boards
     FROM club_members cm JOIN users u ON u.id = cm.user_id
     WHERE cm.club_id = ?
     ORDER BY CASE cm.role WHEN 'owner' THEN 0 WHEN 'admin' THEN 1 ELSE 2 END,
              lower(COALESCE(u.display_name, u.username))`
  ).all(clubId) as unknown as ClubMember[];
}

export function clubUsersForLeaderboard(clubId: number): User[] {
  return db().prepare(
    "SELECT u.* FROM club_members cm JOIN users u ON u.id = cm.user_id WHERE cm.club_id = ?"
  ).all(clubId) as unknown as User[];
}

function tokenHash(token: string): string {
  return crypto.createHash("sha256").update(token).digest("hex");
}

export function activeInvitesForClub(clubId: number): ClubInviteSummary[] {
  return db().prepare(
    `SELECT id, created_at, expires_at, max_uses, use_count FROM club_invites
     WHERE club_id = ? AND revoked_at IS NULL
       AND (expires_at IS NULL OR expires_at > ?)
       AND (max_uses IS NULL OR use_count < max_uses)
     ORDER BY created_at DESC`
  ).all(clubId, new Date().toISOString()) as unknown as ClubInviteSummary[];
}

export function createInvite(slug: string, userId: number, revokeExisting = false): string {
  const { club } = requireManager(slug, userId);
  const now = new Date().toISOString();
  if (!revokeExisting && !clubHasEntitlement(club.id, "multiple_invites")) {
    const active = db().prepare(
      `SELECT COUNT(*) AS n FROM club_invites WHERE club_id = ? AND revoked_at IS NULL
       AND (expires_at IS NULL OR expires_at > ?) AND (max_uses IS NULL OR use_count < max_uses)`
    ).get(club.id, now) as unknown as { n: number };
    if (Number(active.n) >= 1) throw new ClubError("Free clubs can keep one active invite. Regenerate it, or use Club Plus for multiple links.", 403);
  }
  const raw = crypto.randomBytes(32).toString("base64url");
  const handle = db();
  handle.exec("BEGIN IMMEDIATE");
  try {
    if (revokeExisting) {
      handle.prepare("UPDATE club_invites SET revoked_at = ? WHERE club_id = ? AND revoked_at IS NULL").run(now, club.id);
    }
    handle.prepare(
      "INSERT INTO club_invites (club_id, token_hash, created_by_user_id, created_at) VALUES (?, ?, ?, ?)"
    ).run(club.id, tokenHash(raw), userId, now);
    handle.exec("COMMIT");
    return raw;
  } catch (error) {
    handle.exec("ROLLBACK");
    throw error;
  }
}

export function revokeInvite(slug: string, userId: number, inviteId: number) {
  const { club } = requireManager(slug, userId);
  const result = db().prepare(
    "UPDATE club_invites SET revoked_at = ? WHERE id = ? AND club_id = ? AND revoked_at IS NULL"
  ).run(new Date().toISOString(), inviteId, club.id);
  if (Number(result.changes) === 0) throw new ClubError("Active invite not found.", 404);
}

export interface InvitePreview {
  club: Club;
  member_count: number;
  already_member: boolean;
  valid: boolean;
}

function inviteRow(rawToken: string) {
  return db().prepare(
    `SELECT i.id AS invite_id, i.club_id, i.created_by_user_id AS invite_created_by_user_id,
            i.expires_at, i.max_uses, i.use_count,
            i.revoked_at, c.*
     FROM club_invites i JOIN clubs c ON c.id = i.club_id
     WHERE i.token_hash = ?`
  ).get(tokenHash(rawToken)) as unknown as (Club & {
    invite_id: number;
    club_id: number;
    invite_created_by_user_id: number;
    expires_at: string | null;
    max_uses: number | null;
    use_count: number;
    revoked_at: string | null;
  }) | undefined;
}

function inviteIsValid(row: { revoked_at: string | null; expires_at: string | null; max_uses: number | null; use_count: number }): boolean {
  if (row.revoked_at) return false;
  if (row.expires_at && row.expires_at <= new Date().toISOString()) return false;
  return row.max_uses == null || row.use_count < row.max_uses;
}

export function previewInvite(rawToken: string, userId: number): InvitePreview | null {
  const row = inviteRow(rawToken);
  if (!row) return null;
  const club = clubBySlug(row.slug)!;
  const count = db().prepare("SELECT COUNT(*) AS n FROM club_members WHERE club_id = ?").get(club.id) as unknown as { n: number };
  return {
    club,
    member_count: Number(count.n),
    already_member: membershipFor(club.id, userId) != null,
    valid: inviteIsValid(row),
  };
}

export function joinClubByInvite(rawToken: string, userId: number): Club {
  const handle = db();
  handle.exec("BEGIN IMMEDIATE");
  try {
    const row = inviteRow(rawToken);
    if (!row || !inviteIsValid(row)) throw new ClubError("This invite is invalid or expired.", 410);
    const club = clubBySlug(row.slug)!;
    if (!membershipFor(club.id, userId)) {
      const memberCount = db().prepare("SELECT COUNT(*) AS n FROM club_members WHERE club_id = ?").get(club.id) as unknown as { n: number };
      const limit = clubHasEntitlement(club.id, "large_club") ? CLUB_PLUS_MEMBER_LIMIT : FREE_CLUB_MEMBER_LIMIT;
      if (Number(memberCount.n) >= limit) {
        throw new ClubError(`This club has reached its ${limit}-member plan limit. Existing members and data are unchanged.`, 409);
      }
      handle.prepare(
        "INSERT INTO club_members (club_id, user_id, role, joined_at, invited_by_user_id) VALUES (?, ?, 'member', ?, ?)"
      ).run(club.id, userId, new Date().toISOString(), row.invite_created_by_user_id);
      handle.prepare("UPDATE club_invites SET use_count = use_count + 1 WHERE id = ?").run(row.invite_id);
      handle.prepare("UPDATE clubs SET updated_at = ? WHERE id = ?").run(new Date().toISOString(), club.id);
    }
    handle.exec("COMMIT");
    return club;
  } catch (error) {
    handle.exec("ROLLBACK");
    throw error;
  }
}

export function leaveClub(slug: string, userId: number) {
  const { club, membership } = requireClubMember(slug, userId);
  if (membership.role === "owner") {
    throw new ClubError("The owner cannot leave without transferring ownership. Ownership transfer is not available yet.", 409);
  }
  db().prepare("DELETE FROM club_members WHERE club_id = ? AND user_id = ?").run(club.id, userId);
}

export function removeClubMember(slug: string, actorId: number, memberId: number) {
  const { club, membership: actor } = requireManager(slug, actorId);
  const target = membershipFor(club.id, memberId);
  if (!target) throw new ClubError("Member not found.", 404);
  if (target.role === "owner") throw new ClubError("The club owner cannot be removed.", 409);
  if (actor.role === "admin" && target.role === "admin") throw new ClubError("Admins cannot remove other admins.", 403);
  db().prepare("DELETE FROM club_members WHERE club_id = ? AND user_id = ?").run(club.id, memberId);
}

export function setClubMemberRole(slug: string, actorId: number, memberId: number, role: "admin" | "member") {
  const { club, membership: actor } = requireClubMember(slug, actorId);
  if (actor.role !== "owner") throw new ClubError("Only the club owner can change roles.", 403);
  const target = membershipFor(club.id, memberId);
  if (!target) throw new ClubError("Member not found.", 404);
  if (target.role === "owner") throw new ClubError("The owner role cannot be changed.", 409);
  db().prepare("UPDATE club_members SET role = ? WHERE club_id = ? AND user_id = ?").run(role, club.id, memberId);
}
