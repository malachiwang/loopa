import Link from "next/link";
import { redirect } from "next/navigation";
import {
  activityFor,
  badgesOf,
  evaluateBadges,
  formatNoise,
  friendsOf,
  profileStats,
  rankOf,
  todayStats,
} from "../../lib/db";
import { BADGE_BY_KEY, computeRatings, RATINGS_DISCLAIMER } from "../../lib/personality";
import { currentUser } from "../../lib/auth";
import { ProfileCard } from "../../components/profile-card";
import { UpgradePrompt } from "../../components/upgrade-prompt";
import { getUserUpgradePrompt } from "../../lib/upgrade-prompts";

export const dynamic = "force-dynamic";

export default async function DashboardPage() {
  const user = await currentUser();
  if (!user) redirect("/login");

  evaluateBadges(user); // idempotent; catches anything earned since last sync
  const today = todayStats(user.id);
  const stats = profileStats(user);
  const ratings = computeRatings(stats);
  const badges = badgesOf(user.id);
  const rank = rankOf(user.username);
  const feed = activityFor([user, ...friendsOf(user.id)], 7, 10);
  const upgradePrompt = getUserUpgradePrompt(user.id, "dashboard");

  return (
    <>
      <h1>Dashboard</h1>
      <p className="muted small">
        @{user.username} · <Link href={`/profile/${user.username}`}>public profile</Link>
        {rank ? ` · rank #${rank} by tickets` : ""} · <Link href="/recap">weekly recap</Link>
        {" · "}
        <span className="faint">playback and sounds live in the Mac widget</span>
      </p>

      {upgradePrompt && <UpgradePrompt prompt={upgradePrompt} />}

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

      <div className="split" style={{ marginTop: "1.5rem" }}>
        <div>
          <h2 style={{ marginTop: 0 }}>Your card</h2>
          <ProfileCard stats={stats} badges={badges} showRatings showBadges />
        </div>
        <div>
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
                    <td className="faint small">{line.note ?? ""}</td>
                  </tr>
                ))}
                <tr>
                  <td className="muted">Chaos Index</td>
                  <td className="num" style={{ fontWeight: 700 }}>
                    {ratings.chaosIndex}
                  </td>
                  <td className="faint small">/ 100</td>
                </tr>
              </tbody>
            </table>
            <p className="faint small" style={{ marginBottom: 0 }}>
              {RATINGS_DISCLAIMER}
            </p>
          </div>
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
          <div className="label">Loops endured</div>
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

      {stats.permission_prompts >= 10 && stats.permission_idle_seconds >= 1800 && (
        <p className="muted small" style={{ maxWidth: 640 }}>
          You&apos;ve waited {formatNoise(stats.permission_idle_seconds)} across {stats.permission_prompts} permission
          prompts. If most of those were approvals in workspaces you trust, it may be worth reviewing per-project
          permission settings for those tools — deliberately, not globally.
        </p>
      )}

      <h2>Badges ({badges.length})</h2>
      {badges.length === 0 ? (
        <p className="muted small">None yet. The first one is embarrassingly easy.</p>
      ) : (
        <div className="pills">
          {badges.map((b) => (
            <span className="pill" key={b.badge_key} title={BADGE_BY_KEY[b.badge_key]?.description}>
              {BADGE_BY_KEY[b.badge_key]?.name ?? b.badge_key}
            </span>
          ))}
        </div>
      )}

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
