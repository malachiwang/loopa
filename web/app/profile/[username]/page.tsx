import Link from "next/link";
import { notFound } from "next/navigation";
import { activityFor, canView, formatNoise, friendshipBetween, profileStats, userByUsername } from "../../../lib/db";
import { currentUser } from "../../../lib/auth";
import { FriendButton } from "./friend-button";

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
        <div>
          <h1>{user.display_name ?? `@${user.username}`}</h1>
          <p className="muted small" style={{ margin: 0 }}>
            @{user.username} · joined {new Date(user.created_at).toLocaleDateString()}
            {user.visibility !== "public" && ` · ${user.visibility === "friends" ? "friends-only" : "private"} profile`}
          </p>
        </div>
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
      </div>

      {user.bio && <p style={{ maxWidth: 560 }}>{user.bio}</p>}

      {!visible ? (
        <div className="panel">
          <p className="muted small" style={{ margin: 0 }}>
            This profile is {user.visibility === "friends" ? "friends-only. Send a friend request to see stats." : "private."}
          </p>
        </div>
      ) : (
        <ProfileBody username={user.username} />
      )}
    </>
  );
}

async function ProfileBody({ username }: { username: string }) {
  const user = userByUsername(username)!;
  const stats = profileStats(user);
  const feed = activityFor([user], 10, 10);

  return (
    <>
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
          <div className="label">Loops</div>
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
        <div className="kpi">
          <div className="label">Top tool</div>
          <div className="value">{stats.favorite_tool ?? "—"}</div>
        </div>
        <div className="kpi">
          <div className="label">Last active</div>
          <div className="value">{stats.last_active_at ? new Date(stats.last_active_at).toLocaleDateString() : "—"}</div>
        </div>
      </div>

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
