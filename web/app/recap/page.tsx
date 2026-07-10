import Link from "next/link";
import { redirect } from "next/navigation";
import { badgesOf, formatNoise, profileStats, weeklyStats } from "../../lib/db";
import { BADGE_BY_KEY, computeArchetype } from "../../lib/personality";
import { currentUser } from "../../lib/auth";

export const dynamic = "force-dynamic";

export default async function RecapPage() {
  const user = await currentUser();
  if (!user) redirect("/login");

  const week = weeklyStats(user.id);
  const stats = profileStats(user);
  const archetype = computeArchetype(stats);
  const weekAgo = new Date(Date.now() - 7 * 86_400_000).toISOString();
  const newBadges = badgesOf(user.id).filter((b) => b.awarded_at >= weekAgo);

  if (week.completions === 0 && week.prompts === 0 && week.noise_seconds === 0) {
    return (
      <>
        <h1>Your Loopa Week</h1>
        <div className="panel" style={{ maxWidth: 520 }}>
          <p style={{ marginTop: 0 }}>Nothing this week. Zero completions, zero prompts, zero noise.</p>
          <p className="muted small" style={{ marginBottom: 0 }}>
            Either you touched grass (congratulations) or the hooks aren&apos;t connected (popover → Coding tools).
            Loopa respects both possibilities equally.
          </p>
        </div>
      </>
    );
  }

  return (
    <>
      <h1>Your Loopa Week</h1>
      <p className="muted small">Last 7 days, from synced events. Times measured; nothing invented.</p>

      <div className="panel" style={{ maxWidth: 560 }}>
        <ul className="feed" style={{ margin: 0 }}>
          <li>
            You completed <strong>{week.completions}</strong> agent run{week.completions === 1 ? "" : "s"}.
          </li>
          <li>
            You spent <strong>{formatNoise(week.noise_seconds)}</strong> in victory noise.
          </li>
          {week.top_tool && (
            <li>
              Your top tool was <strong>{week.top_tool}</strong>.
            </li>
          )}
          <li>
            You lost <strong>{formatNoise(week.permission_idle)}</strong> to permission prompts
            {week.prompts > 0 ? ` (${week.prompts} of them)` : ""}.
          </li>
          <li>
            Agents finished and waited <strong>{formatNoise(week.post_ticket_idle)}</strong> for you to notice.
          </li>
          {week.most_chaotic_day && (
            <li>
              Most chaotic day: <strong>{week.most_chaotic_day.day}</strong> — {week.most_chaotic_day.completions}{" "}
              completions, {formatNoise(week.most_chaotic_day.idle)} idle.
            </li>
          )}
          <li>
            Current streak: <strong>{stats.current_streak_days} day{stats.current_streak_days === 1 ? "" : "s"}</strong>.
          </li>
          <li>
            Your archetype: <strong>{archetype.name}</strong>. {archetype.blurb}
          </li>
        </ul>
      </div>

      {newBadges.length > 0 && (
        <>
          <h2>New badges this week</h2>
          <div className="pills">
            {newBadges.map((b) => (
              <span className="pill active" key={b.badge_key} title={BADGE_BY_KEY[b.badge_key]?.description}>
                {BADGE_BY_KEY[b.badge_key]?.name ?? b.badge_key}
              </span>
            ))}
          </div>
        </>
      )}

      <p className="faint small">
        Top model and API-equivalent cost: unavailable — no model/token data is synced, so this recap refuses to
        speculate. <Link href="/dashboard">Back to dashboard</Link>.
      </p>
    </>
  );
}
