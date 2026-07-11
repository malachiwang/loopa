import Link from "next/link";
import { BOARD_GROUPS, formatNoise, leaderboard, weeklyChaosScore, type BoardKey, type ProfileStats } from "../../lib/db";
import { computeRatings } from "../../lib/personality";
import { currentUser } from "../../lib/auth";
import { Avatar } from "../../components/avatar";

export const dynamic = "force-dynamic";

const ALL_KEYS = new Set<string>([...BOARD_GROUPS.flatMap((g) => g.boards.map((b) => b.key)), "friends"]);

function metric(board: BoardKey, row: ProfileStats): string {
  switch (board) {
    case "streak":
      return `${row.current_streak_days}d`;
    case "permission":
      return row.avg_permission_response_seconds != null ? formatNoise(row.avg_permission_response_seconds) : "—";
    case "loops":
      return String(row.loops_finished);
    case "noise":
      return formatNoise(row.victory_noise_seconds);
    case "idle":
      return formatNoise(row.post_ticket_idle_seconds);
    case "weeklychaos":
      return formatNoise(weeklyChaosScore(row.user_id));
    case "level":
      return `Lv ${computeRatings(row).level}`;
    case "chaos":
      return String(computeRatings(row).chaosIndex);
    case "badges":
      return String(row.badge_count);
    case "claude":
    case "codex":
    case "gemini":
    case "grok":
      return String(row.source_counts[board] ?? 0);
    default:
      return String(row.tickets_completed);
  }
}

const METRIC_LABEL: Record<string, string> = {
  tickets: "Tickets",
  friends: "Tickets",
  streak: "Streak",
  permission: "Avg response",
  loops: "Loops",
  noise: "Noise",
  idle: "Idle",
  weeklychaos: "Chaos (7d)",
  level: "Level",
  chaos: "Chaos Index",
  badges: "Badges",
  claude: "Claude tickets",
  codex: "Codex tickets",
  gemini: "Gemini tickets",
  grok: "Grok tickets",
};

export default async function LeaderboardPage({ searchParams }: { searchParams: Promise<{ board?: string; page?: string }> }) {
  const params = await searchParams;
  const board = (ALL_KEYS.has(params.board ?? "") ? params.board : "tickets") as BoardKey;
  const page = Math.max(1, Number(params.page) || 1);
  const viewer = await currentUser();
  const { rows, page: currentPage, totalPages, totalRows } = leaderboard(board, viewer, page);
  const rankOffset = (currentPage - 1) * 25;
  const activeNote = BOARD_GROUPS.flatMap((g) => g.boards).find((b) => b.key === board)?.note;

  return (
    <>
      <h1>Leaderboard</h1>
      <p className="muted small">
        Ranked by tickets by default. Victory noise never ranks the main board — leaving music on all night is
        dedication, not productivity.
      </p>

      {BOARD_GROUPS.map((group) => (
        <div key={group.group}>
          <h2>{group.group}</h2>
          <div className="pills">
            {group.boards.map((b) => (
              <Link key={b.key} href={`/leaderboard?board=${b.key}`}>
                <span className={`pill${board === b.key ? " active" : ""}`}>{b.label}</span>
              </Link>
            ))}
          </div>
        </div>
      ))}
      {viewer && (
        <div>
          <h2>Personal</h2>
          <div className="pills">
            <Link href="/leaderboard?board=friends">
              <span className={`pill${board === "friends" ? " active" : ""}`}>Friends</span>
            </Link>
          </div>
        </div>
      )}

      {activeNote && <p className="faint small">{activeNote}</p>}

      {rows.length === 0 ? (
        <div className="panel">
          <p className="muted small" style={{ margin: 0 }}>
            {board === "friends"
              ? "No friends with stats yet. Send some requests on the Friends page."
              : "No one has looped yet. Trigger Loopa from the Mac app to show up here."}
          </p>
        </div>
      ) : (
        <table>
          <thead>
            <tr>
              <th>#</th>
              <th>User</th>
              <th className="num">{METRIC_LABEL[board]}</th>
              <th className="num">Streak</th>
              <th className="num">Noise</th>
              <th className="num">Loops</th>
              <th>Top tool</th>
            </tr>
          </thead>
          <tbody>
            {rows.map((row, i) => (
              <tr key={row.username}>
                <td className="rank">{rankOffset + i + 1}</td>
                <td>
                  <span className="user-cell">
                    <Avatar user={row} size={24} />
                    <Link href={`/profile/${row.username}`}>@{row.username}</Link>
                  </span>
                </td>
                <td className="num">{metric(board, row)}</td>
                <td className="num">{row.current_streak_days}d</td>
                <td className="num">{formatNoise(row.victory_noise_seconds)}</td>
                <td className="num">{row.loops_finished}</td>
                <td>{row.favorite_tool ?? "—"}</td>
              </tr>
            ))}
          </tbody>
        </table>
      )}
      {totalPages > 1 && (
        <div className="pager">
          {currentPage > 1 && <Link href={`/leaderboard?board=${board}&page=${currentPage - 1}`}>← Prev</Link>}
          <span>
            Page {currentPage} of {totalPages} · {totalRows} ranked
          </span>
          {currentPage < totalPages && <Link href={`/leaderboard?board=${board}&page=${currentPage + 1}`}>Next →</Link>}
        </div>
      )}
    </>
  );
}
