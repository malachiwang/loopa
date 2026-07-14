import Link from "next/link";
import { notFound } from "next/navigation";
import {
  activityFor,
  badgesOf,
  canView,
  formatNoise,
  friendshipBetween,
  profileStats,
  userByUsername,
  type ProfileStats,
  type User,
} from "../../../lib/db";
import { BADGE_BY_KEY, computeArchetype, computeRatings, RATINGS_DISCLAIMER, type Ratings } from "../../../lib/personality";
import { currentUser } from "../../../lib/auth";
import { Avatar } from "../../../components/avatar";
import { Badge, GradeChip, KpiGrid, Panel, StatPanel, Tag } from "../../../components/ui";
import { FriendButton } from "./friend-button";
import { CopyLinkButton } from "./copy-link";

export const dynamic = "force-dynamic";

export default async function ProfilePage({ params }: { params: Promise<{ username: string }> }) {
  const { username } = await params;
  const user = userByUsername(username);
  if (!user) notFound();

  const viewer = await currentUser();
  const visible = canView(user, viewer);
  const isSelf = viewer?.id === user.id;
  const friendship = viewer && !isSelf ? friendshipBetween(viewer.id, user.id) : null;

  const stats = visible ? profileStats(user) : null;
  const ratings = stats ? computeRatings(stats) : null;
  const archetype = stats ? computeArchetype(stats) : null;

  return (
    <>
      <div style={{ display: "flex", alignItems: "center", gap: 20, flexWrap: "wrap", marginBottom: 20 }}>
        <Avatar user={user} size={88} radius="var(--radius-lg)" />
        <div style={{ display: "flex", flexDirection: "column", gap: 6, flex: 1, minWidth: 200 }}>
          <div style={{ display: "flex", alignItems: "center", gap: 12, flexWrap: "wrap" }}>
            <h1 style={{ margin: 0 }}>{user.display_name ?? `@${user.username}`}</h1>
            {ratings && <Tag tone="amber" variant="solid">Lv {ratings.level}</Tag>}
          </div>
          <div style={{ display: "flex", alignItems: "center", gap: 10, flexWrap: "wrap" }}>
            <span style={{ fontFamily: "var(--font-mono)", fontSize: 13, color: "var(--muted)" }}>@{user.username}</span>
            <span style={{ color: "var(--faint)" }}>·</span>
            <span style={{ fontFamily: "var(--font-mono)", fontSize: 13, color: "var(--faint)" }}>joined {new Date(user.created_at).toLocaleDateString()}</span>
            {archetype && (user.show_ratings === 1 || isSelf) && (
              <>
                <span style={{ color: "var(--faint)" }}>·</span>
                <span style={{ fontFamily: "var(--font-mono)", fontSize: 13, color: "var(--accent-text)" }}>{archetype.name}</span>
              </>
            )}
            {user.visibility !== "public" && (
              <>
                <span style={{ color: "var(--faint)" }}>·</span>
                <span className="faint small">{user.visibility === "friends" ? "friends-only" : "private"} profile</span>
              </>
            )}
          </div>
        </div>
        <span className="row">
          <CopyLinkButton username={user.username} />
          {viewer && !isSelf && (
            <FriendButton username={user.username} status={friendship?.status ?? null} requestedByMe={friendship?.requester_id === viewer.id} />
          )}
          {isSelf && (
            <Link className="cta secondary" href="/settings">
              Edit profile
            </Link>
          )}
        </span>
      </div>

      {user.bio && <p style={{ maxWidth: 560 }}>{user.bio}</p>}

      {!visible || !stats || !ratings ? (
        <Panel>
          <p className="muted small" style={{ margin: 0 }}>
            This profile is {user.visibility === "friends" ? "friends-only. Send a friend request to see stats." : "private."}
          </p>
        </Panel>
      ) : (
        <ProfileBody user={user} stats={stats} ratings={ratings} isSelf={isSelf} />
      )}
    </>
  );
}

function ProfileBody({ user, stats, ratings, isSelf }: { user: User; stats: ProfileStats; ratings: Ratings; isSelf: boolean }) {
  const showRatings = isSelf || user.show_ratings === 1;
  const showBadges = isSelf || user.show_badges === 1;
  const showBreakdown = isSelf || user.show_breakdown === 1;
  const badges = showBadges ? badgesOf(user.id) : [];
  const feed = activityFor([user], 10, 10);

  return (
    <>
      <StatPanel
        items={[
          { label: "Loops endured", value: stats.loops_finished.toLocaleString(), featured: true, sub: "the basic unit of damage" },
          { label: "Victory noise", value: formatNoise(stats.victory_noise_seconds), tone: "copper", sub: "measured playback" },
          { label: "Chaos index", value: ratings.chaosIndex, tone: "ember", sub: "weighted by vibes" },
          { label: "Streak", value: `${stats.current_streak_days}d`, tone: "amber", sub: "current run" },
        ]}
      />

      <div className="split" style={{ marginTop: "1.1rem", alignItems: "flex-start" }}>
        <div>
          <h2 style={{ marginTop: 0 }}>Engineer rating</h2>
          {showRatings ? (
            <Panel style={{ display: "flex", flexDirection: "column", gap: "0.55rem" }}>
              {ratings.lines.map((line) => (
                <div key={line.key} style={{ display: "flex", alignItems: "center", gap: "0.7rem" }}>
                  <GradeChip grade={line.grade} size="sm" />
                  <span style={{ fontSize: "0.9rem", color: "var(--text-hi)" }}>{line.label}</span>
                </div>
              ))}
              <p className="faint small" style={{ margin: "0.6rem 0 0", fontFamily: "var(--font-mono)" }}>{RATINGS_DISCLAIMER}</p>
            </Panel>
          ) : (
            <p className="muted small">Hidden by this user. Respect the mystery.</p>
          )}
        </div>
        <div>
          <h2 style={{ marginTop: 0 }}>Badges {showBadges ? `(${badges.length})` : ""}</h2>
          {!showBadges ? (
            <p className="muted small">Hidden by this user.</p>
          ) : badges.length === 0 ? (
            <p className="muted small">No badges yet. Suspiciously well-adjusted.</p>
          ) : (
            <div style={{ display: "flex", flexWrap: "wrap", gap: "0.6rem" }}>
              {badges.map((b) => (
                <Badge key={b.badge_key} name={BADGE_BY_KEY[b.badge_key]?.name ?? b.badge_key} description={BADGE_BY_KEY[b.badge_key]?.description} />
              ))}
            </div>
          )}
        </div>
      </div>

      <h2>Stats</h2>
      <KpiGrid
        items={[
          { label: "Tickets", value: stats.tickets_completed },
          { label: "Permission idle", value: formatNoise(stats.permission_idle_seconds) },
          { label: "Post-ticket idle", value: formatNoise(stats.post_ticket_idle_seconds) },
          ...(showBreakdown ? [{ label: "Top tool", value: stats.favorite_tool ?? "—" }] : []),
          { label: "Last active", value: stats.last_active_at ? new Date(stats.last_active_at).toLocaleDateString() : "—" },
        ]}
      />

      <h2>Recent activity</h2>
      {feed.length === 0 ? (
        <p className="muted small">No public activity yet.</p>
      ) : (
        <ul className="feed">
          {feed.map((item, i) => (
            <li key={i}>
              @{item.username} {item.text}
              <span className="day">{item.day}</span>
            </li>
          ))}
        </ul>
      )}

      <p className="faint small" style={{ marginTop: "1rem" }}>Stats only: counts, streaks, and idle time. Nothing about what was actually built.</p>
    </>
  );
}
