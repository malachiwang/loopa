import Link from "next/link";
import { redirect } from "next/navigation";
import { formatNoise, friendsOf, pendingRequestsFor, profileStats, weeklyStats, type ProfileStats } from "../../lib/db";
import { computeArchetype } from "../../lib/personality";
import { currentUser } from "../../lib/auth";
import { Avatar } from "../../components/avatar";
import { AddFriendForm, RespondButtons } from "./friend-actions";

export const dynamic = "force-dynamic";

export default async function FriendsPage() {
  const user = await currentUser();
  if (!user) redirect("/login");

  const friends = friendsOf(user.id).map(profileStats);
  const pending = pendingRequestsFor(user.id);
  const mine = profileStats(user);
  const myWeek = weeklyStats(user.id);
  const friendWeeks = friends.map((f) => ({ stats: f, week: weeklyStats(f.user_id) }));

  return (
    <>
      <h1>Friends</h1>
      <p className="muted small">
        Friend requests, both directions. Friends can see friends-only profiles and share a{" "}
        <Link href="/leaderboard?tab=friends&period=week">friends leaderboard</Link>.
      </p>

      <h2>Add a friend</h2>
      <AddFriendForm />

      {pending.length > 0 && (
        <>
          <h2>Requests</h2>
          {pending.map((req) => (
            <div className="panel row" key={req.id} style={{ justifyContent: "space-between" }}>
              <span>
                <Link href={`/profile/${req.requester.username}`}>@{req.requester.username}</Link>{" "}
                <span className="faint small">wants to compare stats with you</span>
              </span>
              <RespondButtons id={req.id} />
            </div>
          ))}
        </>
      )}

      {friends.length > 0 && (
        <>
          <h2>This week, you vs your circle</h2>
          <WeeklyComparison mine={mine} myWeek={myWeek} friendWeeks={friendWeeks} />
        </>
      )}

      <h2>Your friends ({friends.length})</h2>
      {friends.length === 0 ? (
        <p className="muted small">No friends yet. Strava without friends is just a diary; same energy here.</p>
      ) : (
        <table>
          <thead>
            <tr>
              <th>User</th>
              <th>Archetype</th>
              <th className="num">Tickets</th>
              <th className="num">Streak</th>
              <th className="num">Noise</th>
              <th>Top tool</th>
            </tr>
          </thead>
          <tbody>
            {friends
              .sort((a, b) => b.tickets_completed - a.tickets_completed)
              .map((f) => (
                <tr key={f.username}>
                  <td>
                    <span className="user-cell">
                      <Avatar user={f} size={24} />
                      <Link href={`/profile/${f.username}`}>@{f.username}</Link>
                    </span>
                  </td>
                  <td className="muted">{computeArchetype(f).name}</td>
                  <td className="num">{f.tickets_completed}</td>
                  <td className="num">{f.current_streak_days}d</td>
                  <td className="num">{formatNoise(f.victory_noise_seconds)}</td>
                  <td>{f.favorite_tool ?? "—"}</td>
                </tr>
              ))}
          </tbody>
        </table>
      )}
    </>
  );
}

function WeeklyComparison({
  mine,
  myWeek,
  friendWeeks,
}: {
  mine: ProfileStats;
  myWeek: ReturnType<typeof weeklyStats>;
  friendWeeks: { stats: ProfileStats; week: ReturnType<typeof weeklyStats> }[];
}) {
  // Callouts: dry, specific, and only when the data says so.
  const callouts: string[] = [];
  const best = [...friendWeeks].sort((a, b) => b.week.completions - a.week.completions)[0];
  if (best) {
    const diff = myWeek.completions - best.week.completions;
    if (diff > 0) {
      callouts.push(`You beat @${best.stats.username} by ${diff} ticket${diff === 1 ? "" : "s"} this week.`);
    } else if (diff < 0) {
      callouts.push(`@${best.stats.username} is ahead of you by ${-diff} ticket${diff === -1 ? "" : "s"} this week.`);
    } else if (myWeek.completions > 0) {
      callouts.push(`You and @${best.stats.username} are tied at ${myWeek.completions} tickets this week. Awkward.`);
    }
  }
  const everyone = [{ stats: mine, week: myWeek }, ...friendWeeks];
  const reflex = everyone
    .filter((e) => e.stats.avg_permission_response_seconds != null)
    .sort((a, b) => (a.stats.avg_permission_response_seconds ?? 0) - (b.stats.avg_permission_response_seconds ?? 0))[0];
  if (reflex) {
    callouts.push(
      reflex.stats.username === mine.username
        ? "You have the fastest permission reflex in your circle."
        : `@${reflex.stats.username} has the fastest permission reflex in your circle.`
    );
  }
  const monk = [...everyone].sort((a, b) => b.stats.loops_finished - a.stats.loops_finished)[0];
  if (monk && monk.stats.loops_finished >= 20) {
    callouts.push(
      monk.stats.username === mine.username
        ? `You are currently the circle's Loop Monk (${monk.stats.loops_finished} loops).`
        : `@${monk.stats.username} is currently the circle's Loop Monk (${monk.stats.loops_finished} loops).`
    );
  }

  return (
    <>
      {callouts.length > 0 && (
        <div className="panel">
          <ul className="feed" style={{ margin: 0 }}>
            {callouts.map((c, i) => (
              <li key={i}>{c}</li>
            ))}
          </ul>
        </div>
      )}
      <table>
        <thead>
          <tr>
            <th>User</th>
            <th className="num">Tickets (7d)</th>
            <th className="num">Permission idle (7d)</th>
            <th className="num">Post-ticket idle (7d)</th>
            <th className="num">Streak</th>
          </tr>
        </thead>
        <tbody>
          {everyone
            .sort((a, b) => b.week.completions - a.week.completions)
            .map(({ stats, week }) => (
              <tr key={stats.username} style={stats.username === mine.username ? { fontWeight: 600 } : undefined}>
                <td>
                  {stats.username === mine.username ? "You" : <Link href={`/profile/${stats.username}`}>@{stats.username}</Link>}
                </td>
                <td className="num">{week.completions}</td>
                <td className="num">{formatNoise(week.permission_idle)}</td>
                <td className="num">{formatNoise(week.post_ticket_idle)}</td>
                <td className="num">{stats.current_streak_days}d</td>
              </tr>
            ))}
        </tbody>
      </table>
    </>
  );
}
