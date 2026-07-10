import Link from "next/link";
import { redirect } from "next/navigation";
import { activityFor, formatNoise, friendsOf, profileStats, rankOf, todayStats } from "../../lib/db";
import { currentUser } from "../../lib/auth";

export const dynamic = "force-dynamic";

export default async function DashboardPage() {
  const user = await currentUser();
  if (!user) redirect("/login");

  const today = todayStats(user.id);
  const stats = profileStats(user);
  const rank = rankOf(user.username);
  const feed = activityFor([user, ...friendsOf(user.id)], 7, 12);

  return (
    <>
      <h1>Dashboard</h1>
      <p className="muted small">
        @{user.username} · <Link href={`/profile/${user.username}`}>public profile</Link>
        {rank ? ` · rank #${rank} by tickets` : ""}
      </p>

      <h2>Today</h2>
      <div className="kpis">
        <div className="kpi">
          <div className="label">Tickets</div>
          <div className="value">{today.tickets}</div>
        </div>
        <div className="kpi">
          <div className="label">Permission idle</div>
          <div className="value">{formatNoise(today.permission_idle)}</div>
          <div className="sub">{today.prompts} prompt{today.prompts === 1 ? "" : "s"}</div>
        </div>
        <div className="kpi">
          <div className="label">Post-ticket idle</div>
          <div className="value">{formatNoise(today.post_ticket_idle)}</div>
          <div className="sub">time before you noticed</div>
        </div>
        <div className="kpi">
          <div className="label">Top tool</div>
          <div className="value">{today.top_tool ?? "—"}</div>
        </div>
      </div>

      <h2>All time</h2>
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
          <div className="label">Loops finished</div>
          <div className="value">{stats.loops_finished}</div>
        </div>
        <div className="kpi">
          <div className="label">Permission idle</div>
          <div className="value">{formatNoise(stats.permission_idle_seconds)}</div>
          <div className="sub">
            {stats.avg_permission_response_seconds != null
              ? `avg ${formatNoise(stats.avg_permission_response_seconds)} / prompt`
              : "no prompts yet"}
          </div>
        </div>
        <div className="kpi">
          <div className="label">Post-ticket idle</div>
          <div className="value">{formatNoise(stats.post_ticket_idle_seconds)}</div>
        </div>
      </div>

      {stats.permission_prompts >= 10 && stats.permission_idle_seconds >= 1800 && (
        <p className="muted small" style={{ maxWidth: 640 }}>
          You&apos;ve waited {formatNoise(stats.permission_idle_seconds)} across {stats.permission_prompts} permission
          prompts. If most of those were approvals in workspaces you trust, it may be worth reviewing per-project
          permission settings for those tools — deliberately, not globally.
        </p>
      )}

      <h2>Usage</h2>
      <div className="kpis">
        <div className="kpi">
          <div className="label">Completions</div>
          <div className="value">{stats.tickets_completed}</div>
        </div>
        <div className="kpi">
          <div className="label">Top model</div>
          <div className="value">{stats.top_model ?? "Unknown"}</div>
          <div className="sub">{stats.top_model ? "" : "no model data synced"}</div>
        </div>
        <div className="kpi">
          <div className="label">API-equivalent cost</div>
          <div className="value">—</div>
          <div className="sub">unavailable: no token counts. Loopa won&apos;t guess.</div>
        </div>
      </div>

      <h2>Recent activity</h2>
      {feed.length === 0 ? (
        <p className="muted small">Nothing yet. Close a ticket; the machines are waiting.</p>
      ) : (
        <ul className="feed">
          {feed.map((item, i) => (
            <li key={i}>
              <Link href={`/profile/${item.username}`}>@{item.username}</Link> {item.text}
              <span className="day">{item.day}</span>
            </li>
          ))}
        </ul>
      )}
    </>
  );
}
