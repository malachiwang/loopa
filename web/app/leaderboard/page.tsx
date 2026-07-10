import Link from "next/link";
import { formatNoise, leaderboard } from "../../lib/db";

export const dynamic = "force-dynamic";

export default async function LeaderboardPage() {
  const rows = leaderboard();

  return (
    <>
      <h1>Leaderboard</h1>
      <p className="muted">
        Ranked by tickets completed. Victory noise is listed but doesn&apos;t rank — leaving the music on all
        night is dedication, not productivity.
      </p>

      {rows.length === 0 ? (
        <div className="panel">
          <p>
            Nobody here yet. <Link href="/login">Sign in</Link>, connect the app, close a ticket.
          </p>
        </div>
      ) : (
        <table>
          <thead>
            <tr>
              <th>#</th>
              <th>User</th>
              <th>Tickets</th>
              <th>Streak</th>
              <th>Victory noise</th>
              <th>Loops</th>
              <th>Top tool</th>
            </tr>
          </thead>
          <tbody>
            {rows.map((row, i) => (
              <tr key={row.username}>
                <td className="rank">{i + 1}</td>
                <td>
                  <Link href={`/profile/${row.username}`}>@{row.username}</Link>
                </td>
                <td>{row.tickets_completed}</td>
                <td>{row.current_streak_days}d</td>
                <td>{formatNoise(row.victory_noise_seconds)}</td>
                <td>{row.loops_finished}</td>
                <td>{row.favorite_tool ?? "—"}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
    </>
  );
}
