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
import { BADGE_BY_KEY, computeArchetype, computeRatings, RATINGS_DISCLAIMER } from "../../lib/personality";
import { currentUser } from "../../lib/auth";
import { ProfileCard } from "../../components/profile-card";
import { UpgradePrompt } from "../../components/upgrade-prompt";
import { getUserUpgradePrompt } from "../../lib/upgrade-prompts";
import { Badge, GradeChip, KpiGrid, Panel, StatPanel } from "../../components/ui";

export const dynamic = "force-dynamic";

export default async function DashboardPage() {
  const user = await currentUser();
  if (!user) redirect("/login");

  evaluateBadges(user); // idempotent; catches anything earned since last sync
  const today = todayStats(user.id);
  const stats = profileStats(user);
  const ratings = computeRatings(stats);
  const archetype = computeArchetype(stats);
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
      <StatPanel
        items={[
          { label: "Loops today", value: today.tickets, featured: true, sub: "since 00:00 UTC" },
          { label: "Permission idle", value: formatNoise(today.permission_idle), tone: "ember", sub: `${today.prompts} prompt${today.prompts === 1 ? "" : "s"}` },
          { label: "Post-ticket idle", value: formatNoise(today.post_ticket_idle), tone: "copper", sub: "before you noticed" },
          { label: "Top tool", value: today.top_tool ?? "—", tone: "steel", sub: "most active today" },
        ]}
      />

      <div className="split" style={{ marginTop: "1.5rem" }}>
        <div>
          <h2 style={{ marginTop: 0 }}>Your card</h2>
          <ProfileCard stats={stats} badges={badges} showRatings showBadges />
        </div>
        <div>
          <h2 style={{ marginTop: 0 }}>Engineer rating</h2>
          <Panel padding={0} style={{ overflow: "hidden" }}>
            <div style={{ padding: "16px 18px", background: "linear-gradient(160deg, var(--accent-soft), transparent 64%)" }}>
              <span className="loopa-label">Archetype</span>
              <strong style={{ display: "block", color: "var(--text-hi)", fontSize: "1.05rem", margin: "6px 0 2px" }}>{archetype.name}</strong>
              <span className="muted small">{archetype.blurb}</span>
              <div style={{ display: "flex", alignItems: "baseline", gap: "0.6rem", marginTop: "0.8rem" }}>
                <span className="loopa-label">Chaos Index</span>
                <span style={{ fontFamily: "var(--font-display)", fontWeight: 700, fontSize: "1.5rem", color: "var(--accent-text)", fontVariantNumeric: "tabular-nums" }}>{ratings.chaosIndex}</span>
                <span className="faint small">/ 100 · Lv {ratings.level}</span>
              </div>
            </div>
            <div style={{ padding: "16px 18px", borderTop: "1px solid var(--border)", display: "flex", flexDirection: "column", gap: "0.55rem" }}>
              {ratings.lines.map((line) => (
                <div key={line.key} style={{ display: "flex", alignItems: "center", gap: "0.7rem" }}>
                  <GradeChip grade={line.grade} size="sm" />
                  <span style={{ fontSize: "0.9rem", color: "var(--text-hi)", width: 160, flex: "none" }}>{line.label}</span>
                  {line.note && <span className="faint small" style={{ fontFamily: "var(--font-mono)", flex: 1 }}>{line.note}</span>}
                </div>
              ))}
              <p className="faint small" style={{ margin: "0.6rem 0 0", fontFamily: "var(--font-mono)" }}>{RATINGS_DISCLAIMER}</p>
            </div>
          </Panel>
        </div>
      </div>

      <h2>All time</h2>
      <StatPanel
        items={[
          { label: "Loops endured", value: stats.loops_finished, featured: true, sub: "the basic unit of damage" },
          { label: "Victory noise", value: formatNoise(stats.victory_noise_seconds), tone: "copper", sub: "dedication, not output" },
          { label: "Streak", value: `${stats.current_streak_days}d`, tone: "amber", sub: "current run" },
          { label: "Tickets", value: stats.tickets_completed, tone: "steel", sub: "closed all time" },
        ]}
      />
      <div style={{ marginTop: "0.75rem" }}>
        <KpiGrid
          items={[
            {
              label: "Permission idle",
              value: formatNoise(stats.permission_idle_seconds),
              sub: stats.avg_permission_response_seconds != null ? `avg ${formatNoise(stats.avg_permission_response_seconds)} / prompt` : "no prompts yet",
            },
            { label: "Post-ticket idle", value: formatNoise(stats.post_ticket_idle_seconds), sub: "before you noticed" },
            { label: "Top model", value: stats.top_model ?? "Unknown", sub: stats.top_model ? "" : "no model data synced" },
            { label: "API-equivalent cost", value: "—", sub: "unavailable: no token counts. Loopa won't guess." },
          ]}
        />
      </div>

      {stats.permission_prompts >= 10 && stats.permission_idle_seconds >= 1800 && (
        <p className="muted small" style={{ maxWidth: 640, marginTop: "1rem" }}>
          You&apos;ve waited {formatNoise(stats.permission_idle_seconds)} across {stats.permission_prompts} permission
          prompts. If most of those were approvals in workspaces you trust, it may be worth reviewing per-project
          permission settings for those tools — deliberately, not globally.
        </p>
      )}

      <h2>Badges ({badges.length})</h2>
      {badges.length === 0 ? (
        <p className="muted small">None yet. The first one is embarrassingly easy.</p>
      ) : (
        <div style={{ display: "flex", flexWrap: "wrap", gap: "0.6rem" }}>
          {badges.map((b) => (
            <Badge
              key={b.badge_key}
              name={BADGE_BY_KEY[b.badge_key]?.name ?? b.badge_key}
              description={BADGE_BY_KEY[b.badge_key]?.description}
            />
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
