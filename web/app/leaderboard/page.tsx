import Link from "next/link";
import { currentUser } from "../../lib/auth";
import {
  BOARD_DEFINITIONS,
  PERIOD_LABELS,
  boardsForTab,
  formatBoardValue,
  runBoards,
  type BoardResult,
  type LeaderboardPeriod,
  type LeaderboardTab,
  type RankedLeaderboardRow,
} from "../../lib/leaderboards";
import { Avatar } from "../../components/avatar";
import { Panel, Pill } from "../../components/ui";
import { UpgradePrompt } from "../../components/upgrade-prompt";
import { userHasEntitlement } from "../../lib/entitlements";
import { getUserUpgradePrompt } from "../../lib/upgrade-prompts";

export const dynamic = "force-dynamic";

const TABS: Array<{ key: LeaderboardTab; label: string }> = [
  { key: "for-you", label: "For You" },
  { key: "global", label: "Global" },
  { key: "agents", label: "Agents" },
  { key: "sounds", label: "Sounds" },
  { key: "chaos", label: "Chaos" },
];
const PERIODS: LeaderboardPeriod[] = ["today", "week", "all"];

function validTab(value: string | undefined, signedIn: boolean): LeaderboardTab {
  const allowed = new Set<LeaderboardTab>([...TABS.map((tab) => tab.key), ...(signedIn ? ["friends" as const] : [])]);
  return value && allowed.has(value as LeaderboardTab) ? value as LeaderboardTab : signedIn ? "for-you" : "global";
}

function validPeriod(value: string | undefined): LeaderboardPeriod {
  return PERIODS.includes(value as LeaderboardPeriod) ? value as LeaderboardPeriod : "week";
}

function boardURL(tab: LeaderboardTab, period: LeaderboardPeriod, board?: string): string {
  const query = new URLSearchParams({ tab, period });
  if (board) query.set("board", board);
  return `/leaderboard?${query.toString()}`;
}

export default async function LeaderboardPage({ searchParams }: {
  searchParams: Promise<{ tab?: string; period?: string; board?: string }>;
}) {
  const params = await searchParams;
  const viewer = await currentUser();
  const tab = validTab(params.tab, viewer != null);
  const period = validPeriod(params.period);

  return (
    <>
      <div className="leaderboard-heading">
        <div>
          <h1>Leaderboard</h1>
          <p className="muted small">What stupid little competition can you win {period === "today" ? "today" : period === "week" ? "this week" : "eventually"}?</p>
        </div>
        <Pill tone="accent">{PERIOD_LABELS[period]}</Pill>
      </div>

      <nav className="leaderboard-tabs" aria-label="Leaderboard sections">
        {[...TABS, ...(viewer ? [{ key: "friends" as const, label: "Friends" }] : [])].map((item) => (
          <Link key={item.key} href={boardURL(item.key, period)} className={tab === item.key ? "active" : ""}>
            {item.label}
          </Link>
        ))}
      </nav>

      <div className="leaderboard-periods" aria-label="Leaderboard time window">
        {PERIODS.map((candidate) => (
          <Link key={candidate} href={boardURL(tab, candidate)}>
            <span className={`pill${period === candidate ? " active" : ""}`}>{PERIOD_LABELS[candidate]}</span>
          </Link>
        ))}
      </div>
      {period !== "all" && <p className="faint small" style={{ marginTop: "-0.65rem" }}>Time windows use UTC because synced events do not carry a user timezone.</p>}

      {tab === "for-you" ? (
        <ForYou viewer={viewer} period={period} selectedBoard={params.board} />
      ) : tab === "sounds" ? (
        <HonestEmpty
          title="Sounds need one more signal"
          copy="No sound identity is synced yet, so Loopa cannot honestly rank tracks, pings, or Rickroll incidents. Pick a sound in the Mac widget and let the agent cook; richer sound boards come after playback metadata is safely recorded."
        />
      ) : (
        <BoardGrid
          results={boardsForTab(tab, period, viewer)}
          tab={tab}
          period={period}
          viewerId={viewer?.id ?? null}
          selectedBoard={params.board}
        />
      )}
    </>
  );
}

function ForYou({ viewer, period, selectedBoard }: {
  viewer: Awaited<ReturnType<typeof currentUser>>;
  period: LeaderboardPeriod;
  selectedBoard?: string;
}) {
  if (!viewer) {
    return <HonestEmpty title="Your boards are offstage" copy="Sign in to see your winnable boards." action={<Link className="cta" href="/login">Sign in</Link>} />;
  }
  if (viewer.on_leaderboards !== 1) {
    return <HonestEmpty title="Leaderboard visibility is off" copy="Your stats stay out of rankings until you enable “Appear on leaderboards” in Settings." action={<Link className="cta secondary" href="/settings">Open settings</Link>} />;
  }

  const candidateIds = ["loops", "noise", "claude", "codex", "gemini", "permission", "post-idle"];
  const candidateBoards = candidateIds
    .map((id) => BOARD_DEFINITIONS.find((board) => board.id === id))
    .filter((board): board is NonNullable<typeof board> => board != null);
  const results = runBoards(candidateBoards, period, viewer)
    .filter((result) => result.viewerRow != null);

  if (results.length === 0) {
    return <HonestEmpty title="Technically a leaderboard. Currently a monologue." copy="Sync a real Loopa event from the Mac app to unlock your winnable boards." />;
  }

  const best = [...results].sort((a, b) => (a.viewerRow?.rank ?? Infinity) - (b.viewerRow?.rank ?? Infinity))[0];
  const passing = results
    .filter((result) => (result.viewerRow?.rank ?? 0) > 1)
    .map((result) => {
      const mine = result.viewerRow!;
      const above = result.rows[mine.rank - 2];
      return { result, above, gap: above ? above.value - mine.value : Infinity };
    })
    .filter((item) => item.above && item.gap >= 0)
    .sort((a, b) => a.gap - b.gap)[0];
  const chaos = results.find((result) => result.definition.id === "permission");
  const advanced = userHasEntitlement(viewer.id, "advanced_for_you");

  if (!advanced) {
    const prompt = getUserUpgradePrompt(viewer.id, "leaderboard");
    return (
      <>
        <div className="for-you-callouts">
          <PersonalCallout label="Your best board" tone={best.definition.tone}>
            #{best.viewerRow!.rank} in {best.definition.title} · {formatBoardValue(best.viewerRow!.value, best.definition)}
          </PersonalCallout>
        </div>
        {prompt ? <UpgradePrompt prompt={prompt} /> : (
          <Panel className="locked-feature-card"><strong>Advanced For You is a Plus surface.</strong><p className="muted small">Basic rankings stay free. Deeper near-you boards and full recap context return with Plus.</p><Link href="/settings#plan">View plan</Link></Panel>
        )}
        <h2>Your basic board</h2>
        <BoardGrid results={results.slice(0, 1)} tab="for-you" period={period} viewerId={viewer.id} selectedBoard={selectedBoard} />
      </>
    );
  }

  return (
    <>
      <div className="for-you-callouts">
        <PersonalCallout label="Your best board" tone={best.definition.tone}>
          #{best.viewerRow!.rank} in {best.definition.title} · {formatBoardValue(best.viewerRow!.value, best.definition)}
        </PersonalCallout>
        {passing && (
          <PersonalCallout label="Closest to passing" tone="working">
            {formatGap(passing.gap, passing.result)} behind @{passing.above!.username} in {passing.result.definition.title}
          </PersonalCallout>
        )}
        {chaos?.viewerRow && (
          <PersonalCallout label="Your chaos rank" tone="paused">
            #{chaos.viewerRow.rank} in Permission Goblins. Entirely ceremonial.
          </PersonalCallout>
        )}
      </div>
      <h2>Near you</h2>
      <NearYou result={best} viewerId={viewer.id} />
      <h2>Your winnable boards</h2>
      <BoardGrid results={results.slice(0, 4)} tab="for-you" period={period} viewerId={viewer.id} selectedBoard={selectedBoard} />
    </>
  );
}

function PersonalCallout({ label, tone, children }: { label: string; tone: "accent" | "paused" | "working" | "idle"; children: React.ReactNode }) {
  return (
    <Panel className={`personal-callout tone-${tone}`}>
      <span className="board-eyebrow">{label}</span>
      <strong>{children}</strong>
    </Panel>
  );
}

function NearYou({ result, viewerId }: { result: BoardResult; viewerId: number }) {
  const viewer = result.viewerRow!;
  const start = Math.max(0, viewer.rank - 3);
  const nearby = result.rows.slice(start, viewer.rank + 2);
  if (result.totalRows === 1) {
    return <Panel><p className="muted small" style={{ margin: 0 }}>Technically #1. Spiritually a solo leaderboard.</p></Panel>;
  }
  return (
    <Panel className="near-you-panel">
      <div className="board-card-heading">
        <div><strong>{result.definition.title}</strong><span>{result.definition.subtitle}</span></div>
      </div>
      <div className="ranking-list">
        {nearby.map((row) => <RankingRow key={row.user_id} row={row} result={result} current={row.user_id === viewerId} />)}
      </div>
    </Panel>
  );
}

function BoardGrid({ results, tab, period, viewerId, selectedBoard }: {
  results: BoardResult[];
  tab: LeaderboardTab;
  period: LeaderboardPeriod;
  viewerId: number | null;
  selectedBoard?: string;
}) {
  if (results.length === 0) return <HonestEmpty title="Technically a leaderboard. Currently a monologue." copy="No eligible activity exists in this window." />;
  return (
    <div className="board-grid">
      {results.map((result) => (
        <BoardCard
          key={result.definition.id}
          result={result}
          period={period}
          viewerId={viewerId}
          expanded={selectedBoard === result.definition.id}
          expandHref={boardURL(tab, period, selectedBoard === result.definition.id ? undefined : result.definition.id)}
        />
      ))}
    </div>
  );
}

function BoardCard({ result, period, viewerId, expanded, expandHref }: {
  result: BoardResult;
  period: LeaderboardPeriod;
  viewerId: number | null;
  expanded: boolean;
  expandHref: string;
}) {
  const visible = result.rows.slice(0, expanded ? 25 : 5);
  const viewerOutside = result.viewerRow && !visible.some((row) => row.user_id === result.viewerRow?.user_id);
  return (
    <article className={`board-card tone-${result.definition.tone}${expanded ? " expanded" : ""}`}>
      <div className="board-card-heading">
        <div>
          <h2>{result.definition.title}</h2>
          <span>{result.definition.subtitle}</span>
        </div>
        <Pill tone={result.definition.tone}>{PERIOD_LABELS[period]}</Pill>
      </div>
      {visible.length === 0 ? (
        <p className="board-empty">{emptyCopy(result.definition.tab)}</p>
      ) : (
        <div className="ranking-list">
          {visible.map((row) => <RankingRow key={row.user_id} row={row} result={result} current={row.user_id === viewerId} />)}
          {viewerOutside && (
            <div className="your-position">
              <span>Your position</span>
              <RankingRow row={result.viewerRow!} result={result} current />
            </div>
          )}
        </div>
      )}
      {result.rows.length > 5 && (
        <Link className="board-expand" href={expandHref}>{expanded ? "Collapse board" : "View top 25"}</Link>
      )}
    </article>
  );
}

function RankingRow({ row, result, current }: { row: RankedLeaderboardRow; result: BoardResult; current: boolean }) {
  const above = row.rank > 1 ? result.rows[row.rank - 2] : null;
  const gap = above ? above.value - row.value : 0;
  return (
    <div className={`ranking-row${current ? " current" : ""}`}>
      <span className="ranking-rank">#{row.rank}</span>
      <Avatar user={row} size={34} />
      <span className="ranking-person">
        <Link href={`/profile/${row.username}`}>{current ? "You" : `@${row.username}`}</Link>
        {row.display_name && row.display_name !== row.username && <small>{row.display_name}</small>}
      </span>
      <span className="ranking-value">
        <strong>{formatBoardValue(row.value, result.definition)}</strong>
        {current && above && gap > 0 && <small>{formatGap(gap, result)} behind #{above.rank}</small>}
      </span>
    </div>
  );
}

function formatGap(gap: number, result: BoardResult): string {
  return formatBoardValue(gap, result.definition);
}

function emptyCopy(tab: BoardResult["definition"]["tab"]): string {
  if (tab === "agents") return "No agent-specific loops yet. Connect Claude Code, Codex, or Gemini CLI.";
  if (tab === "chaos") return "No chaos yet. Suspiciously healthy.";
  if (tab === "friends") return "No friend activity in this window. A peaceful group chat.";
  return "No one has looped here yet. Trigger Loopa from the Mac app to show up.";
}

function HonestEmpty({ title, copy, action }: { title: string; copy: string; action?: React.ReactNode }) {
  return (
    <Panel className="leaderboard-empty">
      <strong>{title}</strong>
      <p className="muted small">{copy}</p>
      {action}
    </Panel>
  );
}
