import { notFound } from "next/navigation";
import { formatNoise, profileStats, userByUsername } from "../../../lib/db";

export const dynamic = "force-dynamic";

export default async function ProfilePage({ params }: { params: Promise<{ username: string }> }) {
  const { username } = await params;
  const user = userByUsername(username);
  if (!user) notFound();
  const stats = profileStats(user);

  return (
    <>
      <h1>@{stats.username}</h1>
      {stats.display_name && <p className="muted">{stats.display_name}</p>}
      <p className="tagline">
        {stats.tickets_completed === 0
          ? "No completions yet. The machines rest."
          : `${stats.tickets_completed} tickets closed while the music played.`}
      </p>

      <div className="statgrid">
        <div className="stat">
          <div className="label">Tickets completed</div>
          <div className="value">{stats.tickets_completed}</div>
        </div>
        <div className="stat">
          <div className="label">Current streak</div>
          <div className="value">{stats.current_streak_days}d</div>
        </div>
        <div className="stat">
          <div className="label">Victory noise</div>
          <div className="value">{formatNoise(stats.victory_noise_seconds)}</div>
        </div>
        <div className="stat">
          <div className="label">Loops finished</div>
          <div className="value">{stats.loops_finished}</div>
        </div>
        <div className="stat">
          <div className="label">Top tool</div>
          <div className="value">{stats.favorite_tool ?? "—"}</div>
        </div>
        <div className="stat">
          <div className="label">Last active</div>
          <div className="value">
            {stats.last_active_at ? new Date(stats.last_active_at).toLocaleDateString() : "—"}
          </div>
        </div>
      </div>

      <p className="muted small">
        Public stats only: completion counts, streaks, noise time, loops, and the top tool. Nothing about what
        was actually built. That&apos;s the deal.
      </p>
    </>
  );
}
