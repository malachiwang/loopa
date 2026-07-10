import Link from "next/link";
import { redirect } from "next/navigation";
import { friendsOf, pendingRequestsFor, profileStats, formatNoise } from "../../lib/db";
import { currentUser } from "../../lib/auth";
import { AddFriendForm, RespondButtons } from "./friend-actions";

export const dynamic = "force-dynamic";

export default async function FriendsPage() {
  const user = await currentUser();
  if (!user) redirect("/login");

  const friends = friendsOf(user.id).map(profileStats);
  const pending = pendingRequestsFor(user.id);

  return (
    <>
      <h1>Friends</h1>
      <p className="muted small">
        Friend requests, both directions. Friends can see friends-only profiles and share a{" "}
        <Link href="/leaderboard?board=friends">friends leaderboard</Link>.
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

      <h2>Your friends ({friends.length})</h2>
      {friends.length === 0 ? (
        <p className="muted small">
          No friends yet. Strava without friends is just a diary; same energy here.
        </p>
      ) : (
        <table>
          <thead>
            <tr>
              <th>User</th>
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
                    <Link href={`/profile/${f.username}`}>@{f.username}</Link>
                  </td>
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
