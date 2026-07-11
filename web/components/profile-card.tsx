import Link from "next/link";
import { formatNoise, type ProfileStats } from "../lib/db";
import { computeArchetype, computeRatings } from "../lib/personality";
import { BADGE_BY_KEY } from "../lib/personality";
import type { Badge } from "../lib/db";
import { Avatar } from "./avatar";

/// The shareable stat card: GitHub-contribution-card energy, not startup
/// confetti. Used on profiles, the dashboard, and /profile/[username]/card.
export function ProfileCard({
  stats,
  badges,
  showRatings,
  showBadges,
}: {
  stats: ProfileStats;
  badges: Badge[];
  showRatings: boolean;
  showBadges: boolean;
}) {
  const archetype = computeArchetype(stats);
  const ratings = computeRatings(stats);
  const topBadges = badges.slice(0, 3);

  return (
    <div className="panel" style={{ maxWidth: 460 }}>
      <div className="row" style={{ justifyContent: "space-between", alignItems: "center" }}>
        <span className="user-cell">
          <Avatar user={stats} size={44} />
          <span>
            <strong style={{ fontSize: "1.05rem" }}>{stats.display_name ?? `@${stats.username}`}</strong>
            <br />
            <span className="faint small">@{stats.username}</span>
          </span>
        </span>
        {showRatings && <span className="pill active">Lv {ratings.level}</span>}
      </div>

      <p style={{ margin: "0.5rem 0 0.15rem", fontWeight: 600 }}>{archetype.name}</p>
      <p className="muted small" style={{ margin: 0 }}>
        {archetype.blurb}
      </p>

      <div className="kpis" style={{ marginTop: "0.8rem" }}>
        <div className="kpi">
          <div className="label">Tickets</div>
          <div className="value">{stats.tickets_completed}</div>
        </div>
        <div className="kpi">
          <div className="label">Streak</div>
          <div className="value">{stats.current_streak_days}d</div>
        </div>
        <div className="kpi">
          <div className="label">Loops endured</div>
          <div className="value">{stats.loops_finished}</div>
        </div>
        <div className="kpi">
          <div className="label">Victory noise</div>
          <div className="value">{formatNoise(stats.victory_noise_seconds)}</div>
        </div>
        <div className="kpi">
          <div className="label">Permission idle</div>
          <div className="value">{formatNoise(stats.permission_idle_seconds)}</div>
        </div>
        <div className="kpi">
          <div className="label">Top tool</div>
          <div className="value">{stats.favorite_tool ?? "—"}</div>
        </div>
      </div>

      {showBadges && topBadges.length > 0 && (
        <p className="row small" style={{ marginBottom: 0, gap: "0.35rem" }}>
          {topBadges.map((b) => (
            <span className="pill" key={b.badge_key} title={BADGE_BY_KEY[b.badge_key]?.description}>
              {BADGE_BY_KEY[b.badge_key]?.name ?? b.badge_key}
            </span>
          ))}
          {badges.length > 3 && <span className="faint small">+{badges.length - 3} more</span>}
        </p>
      )}

      <p className="faint small" style={{ marginBottom: 0, marginTop: "0.6rem" }}>
        <Link href={`/profile/${stats.username}`}>loopa profile</Link> · stats measured by a music widget
      </p>
    </div>
  );
}
