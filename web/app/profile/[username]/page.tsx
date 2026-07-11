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
} from "../../../lib/db";
import { BADGE_BY_KEY, computeRatings, RATINGS_DISCLAIMER } from "../../../lib/personality";
import { currentUser } from "../../../lib/auth";
import { Avatar } from "../../../components/avatar";
import { ProfileCard } from "../../../components/profile-card";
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

  return (
    <>
      <div className="row" style={{ justifyContent: "space-between" }}>
        <span className="user-cell" style={{ gap: "0.8rem" }}>
          <Avatar user={user} size={64} />
          <div>
            <h1 style={{ marginBottom: 0 }}>{user.display_name ?? `@${user.username}`}</h1>
            <p className="muted small" style={{ margin: 0 }}>
              @{user.username} · joined {new Date(user.created_at).toLocaleDateString()}
              {user.visibility !== "public" && ` · ${user.visibility === "friends" ? "friends-only" : "private"} profile`}
            </p>
          </div>
        </span>
        <span className="row">
          <CopyLinkButton username={user.username} />
          {viewer && !isSelf && (
            <FriendButton
              username={user.username}
              status={friendship?.status ?? null}
              requestedByMe={friendship?.requester_id === viewer.id}
            />
          )}
          {isSelf && (
            <Link className="cta secondary" href="/settings">
              Edit profile
            </Link>
          )}
        </span>
      </div>

      {user.bio && <p style={{ maxWidth: 560 }}>{user.bio}</p>}

      {!visible ? (
        <div className="panel">
          <p className="muted small" style={{ margin: 0 }}>
            This profile is {user.visibility === "friends" ? "friends-only. Send a friend request to see stats." : "private."}
          </p>
        </div>
      ) : (
        <ProfileBody username={user.username} isSelf={isSelf} />
      )}
    </>
  );
}

async function ProfileBody({ username, isSelf }: { username: string; isSelf: boolean }) {
  const user = userByUsername(username)!;
  const stats = profileStats(user);
  // Personality visibility flags apply to other viewers; you always see your own.
  const showRatings = isSelf || user.show_ratings === 1;
  const showBadges = isSelf || user.show_badges === 1;
  const showBreakdown = isSelf || user.show_breakdown === 1;
  const badges = showBadges ? badgesOf(user.id) : [];
  const ratings = computeRatings(stats);
  const feed = activityFor([user], 10, 10);

  return (
    <>
      <div className="split">
        <div>
          <h2 style={{ marginTop: 0 }}>Card</h2>
          <ProfileCard stats={stats} badges={badges} showRatings={showRatings} showBadges={showBadges} />
        </div>
        <div>
          {showRatings ? (
            <>
              <h2 style={{ marginTop: 0 }}>Engineer rating</h2>
              <div className="panel">
                <table>
                  <tbody>
                    {ratings.lines.map((line) => (
                      <tr key={line.key}>
                        <td className="muted">{line.label}</td>
                        <td className="num" style={{ fontWeight: 700 }}>
                          {line.grade}
                        </td>
                      </tr>
                    ))}
                    <tr>
                      <td className="muted">Chaos Index</td>
                      <td className="num" style={{ fontWeight: 700 }}>
                        {ratings.chaosIndex}
                      </td>
                    </tr>
                  </tbody>
                </table>
                <p className="faint small" style={{ marginBottom: 0 }}>
                  {RATINGS_DISCLAIMER}
                </p>
              </div>
            </>
          ) : (
            <>
              <h2 style={{ marginTop: 0 }}>Engineer rating</h2>
              <p className="muted small">Hidden by this user. Respect the mystery.</p>
            </>
          )}
        </div>
      </div>

      <h2>Stats</h2>
      <div className="kpis">
        <div className="kpi">
          <div className="label">Tickets</div>
          <div className="value">{stats.tickets_completed}</div>
        </div>
        <div className="kpi">
          <div className="label">Streak</div>
          <div className="value">{stats.current_streak_days}d</div>
        </div>
        <div className="kpi">
          <div className="label">Victory noise</div>
          <div className="value">{formatNoise(stats.victory_noise_seconds)}</div>
        </div>
        <div className="kpi">
          <div className="label">Loops endured</div>
          <div className="value">{stats.loops_finished}</div>
        </div>
        <div className="kpi">
          <div className="label">Permission idle</div>
          <div className="value">{formatNoise(stats.permission_idle_seconds)}</div>
        </div>
        <div className="kpi">
          <div className="label">Post-ticket idle</div>
          <div className="value">{formatNoise(stats.post_ticket_idle_seconds)}</div>
        </div>
        {showBreakdown && (
          <div className="kpi">
            <div className="label">Top tool</div>
            <div className="value">{stats.favorite_tool ?? "—"}</div>
          </div>
        )}
        <div className="kpi">
          <div className="label">Last active</div>
          <div className="value">{stats.last_active_at ? new Date(stats.last_active_at).toLocaleDateString() : "—"}</div>
        </div>
      </div>

      {showBadges && badges.length > 0 && (
        <>
          <h2>Badges ({badges.length})</h2>
          <div className="pills">
            {badges.map((b) => (
              <span className="pill" key={b.badge_key} title={BADGE_BY_KEY[b.badge_key]?.description}>
                {BADGE_BY_KEY[b.badge_key]?.name ?? b.badge_key}
              </span>
            ))}
          </div>
        </>
      )}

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

      <p className="faint small">
        Stats only: counts, streaks, and idle time. Nothing about what was actually built.
      </p>
    </>
  );
}
