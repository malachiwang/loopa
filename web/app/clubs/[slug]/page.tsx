import Link from "next/link";
import { notFound, redirect } from "next/navigation";
import { Avatar } from "../../../components/avatar";
import { Pill } from "../../../components/ui";
import { currentUser } from "../../../lib/auth";
import { canView } from "../../../lib/db";
import {
  activeInvitesForClub,
  ClubError,
  clubUsersForLeaderboard,
  membersOfClub,
  requireClubMember,
} from "../../../lib/clubs";
import {
  CLUB_BOARD_DEFINITIONS,
  formatBoardValue,
  PERIOD_LABELS,
  runClubBoards,
  type BoardResult,
  type LeaderboardPeriod,
} from "../../../lib/leaderboards";
import { InviteControls, LeaveClubButton, RemoveMemberButton, RoleButton } from "./club-controls";
import { ClubPlanPanel } from "../../../components/plan-controls";
import { UpgradePrompt } from "../../../components/upgrade-prompt";
import { clubHasEntitlement, getClubEntitlements } from "../../../lib/entitlements";
import { getClubUpgradePrompt } from "../../../lib/upgrade-prompts";

export const dynamic = "force-dynamic";

type ClubTab = "leaderboard" | "members" | "invite";
const PERIODS: LeaderboardPeriod[] = ["today", "week", "all"];

function clubURL(slug: string, tab: ClubTab, period: LeaderboardPeriod, board?: string) {
  const query = new URLSearchParams({ tab, period });
  if (board) query.set("board", board);
  return `/clubs/${slug}?${query.toString()}`;
}

export default async function ClubPage({ params, searchParams }: {
  params: Promise<{ slug: string }>;
  searchParams: Promise<{ tab?: string; period?: string; board?: string }>;
}) {
  const user = await currentUser();
  const { slug } = await params;
  if (!user) redirect(`/login?next=${encodeURIComponent(`/clubs/${slug}`)}`);
  let access;
  try {
    access = requireClubMember(slug, user.id);
  } catch (error) {
    if (error instanceof ClubError && (error.status === 403 || error.status === 404)) notFound();
    throw error;
  }
  const query = await searchParams;
  const tab: ClubTab = query.tab === "members" || query.tab === "invite" ? query.tab : "leaderboard";
  const period: LeaderboardPeriod = PERIODS.includes(query.period as LeaderboardPeriod) ? query.period as LeaderboardPeriod : "week";
  const members = membersOfClub(access.club.id);
  const clubUsers = clubUsersForLeaderboard(access.club.id);
  const manager = access.membership.role === "owner" || access.membership.role === "admin";
  const invites = manager ? activeInvitesForClub(access.club.id) : [];
  const clubEntitlements = getClubEntitlements(access.club.id);
  const contextualPrompt = getClubUpgradePrompt(access.club.id, slug, user.id, members.length);

  return (
    <>
      <header className="club-hero">
        <span className="club-mark large" aria-hidden="true">{access.club.name.slice(0, 2).toUpperCase()}</span>
        <div className="club-hero-copy">
          <div className="row"><h1>{access.club.name}</h1><Pill tone="idle">Private club</Pill>{clubEntitlements.club_plus_active && <Pill tone="accent">Club Plus</Pill>}</div>
          <p className="muted">{access.club.description || "A private Loopa leaderboard room."}</p>
          <span className="faint small">{members.length} member{members.length === 1 ? "" : "s"} · Your role: {access.membership.role}</span>
        </div>
      </header>
      <p className="club-privacy-note">Club leaderboards are visible only to club members. Members with leaderboard visibility turned off are omitted.</p>

      {contextualPrompt && <UpgradePrompt prompt={contextualPrompt} />}

      <nav className="leaderboard-tabs club-tabs" aria-label="Club sections">
        {(["leaderboard", "members", ...(manager ? ["invite"] : [])] as ClubTab[]).map((item) => (
          <Link key={item} className={tab === item ? "active" : ""} href={clubURL(slug, item, period)}>{item[0].toUpperCase() + item.slice(1)}</Link>
        ))}
      </nav>

      {tab === "leaderboard" && (
        <ClubLeaderboard slug={slug} period={period} viewerId={user.id} members={clubUsers} selectedBoard={query.board} advanced={clubHasEntitlement(access.club.id, "advanced_club_boards")} />
      )}
      {tab === "members" && (
        <section>
          <div className="club-section-heading"><div><h2>Members</h2><p className="muted small">The entire damage circle. No raw IDs, no manager analytics.</p></div></div>
          <div className="club-member-list">
            {members.map((member) => {
              const fullUser = clubUsers.find((candidate) => candidate.id === member.user_id)!;
              const profileVisible = canView(fullUser, user);
              const canRemove = member.role !== "owner" && member.user_id !== user.id &&
                (access.membership.role === "owner" || (access.membership.role === "admin" && member.role === "member"));
              return (
                <div className="club-member-row" key={member.user_id}>
                  <Avatar user={member} size={38} />
                  <span className="club-member-name">
                    {profileVisible ? <Link href={`/profile/${member.username}`}>{member.display_name || `@${member.username}`}</Link> : <strong>{member.display_name || `@${member.username}`}</strong>}
                    <small>@{member.username} · joined {new Date(member.joined_at).toLocaleDateString("en-US", { year: "numeric", month: "short", day: "numeric", timeZone: "UTC" })}</small>
                  </span>
                  <Pill tone={member.role === "owner" ? "accent" : member.role === "admin" ? "working" : "idle"}>{member.role}</Pill>
                  {(canRemove || (access.membership.role === "owner" && member.role !== "owner")) && (
                    <span className="club-member-actions">
                      {access.membership.role === "owner" && member.role !== "owner" && <RoleButton slug={slug} memberId={member.user_id} role={member.role} />}
                      {canRemove && <RemoveMemberButton slug={slug} memberId={member.user_id} username={member.username} />}
                    </span>
                  )}
                </div>
              );
            })}
          </div>
          {access.membership.role !== "owner" && <div className="club-leave"><LeaveClubButton slug={slug} /></div>}
          {access.membership.role === "owner" && <p className="faint small">Owners cannot leave until ownership transfer exists. That prevents ownerless clubs.</p>}
        </section>
      )}
      {tab === "invite" && manager && (
        <section className="club-invite-section">
          <h2>Invite someone into the damage circle</h2>
          <p className="muted small">Anyone with a valid link can preview the club and choose whether to join.</p>
          <InviteControls slug={slug} activeInvites={invites} multipleInvites={clubHasEntitlement(access.club.id, "multiple_invites")} />
        </section>
      )}
      <ClubPlanPanel slug={slug} entitlements={clubEntitlements} manager={manager} contextualPromptShown={contextualPrompt != null} />
    </>
  );
}

function ClubLeaderboard({ slug, period, viewerId, members, selectedBoard, advanced }: {
  slug: string;
  period: LeaderboardPeriod;
  viewerId: number;
  members: ReturnType<typeof clubUsersForLeaderboard>;
  selectedBoard?: string;
  advanced: boolean;
}) {
  const viewer = members.find((member) => member.id === viewerId)!;
  const basicIds = new Set(["club-loops", "club-noise", "club-claude", "club-codex", "club-gemini"]);
  const definitions = advanced ? CLUB_BOARD_DEFINITIONS : CLUB_BOARD_DEFINITIONS.filter((board) => basicIds.has(board.id));
  const results = runClubBoards(definitions, period, viewer, members);
  const eligibleCount = members.filter((member) => member.on_leaderboards === 1).length;
  return (
    <>
      <div className="leaderboard-periods" aria-label="Club leaderboard time window">
        {PERIODS.map((candidate) => <Link key={candidate} href={clubURL(slug, "leaderboard", candidate)}><span className={`pill${period === candidate ? " active" : ""}`}>{PERIOD_LABELS[candidate]}</span></Link>)}
      </div>
      {period !== "all" && <p className="faint small">Time windows and Late Night Loops use UTC because synced events do not carry user timezones.</p>}
      {eligibleCount === 1 && <p className="club-solo-note">Technically #1. Spiritually a solo club.</p>}
      <div className="board-grid">
        {results.map((result) => <ClubBoardCard key={result.definition.id} result={result} period={period} viewerId={viewerId} expanded={selectedBoard === result.definition.id} href={clubURL(slug, "leaderboard", period, selectedBoard === result.definition.id ? undefined : result.definition.id)} />)}
      </div>
      {!advanced && <div className="locked-feature-card panel"><span className="upgrade-prompt-label">Club Plus</span><strong>Five deeper boards are offstage.</strong><p className="muted small">Permission Goblins, Post-Ticket Ghosts, Late Night Loops, Multi-Agent Circus, and Active Days unlock during Club Plus. Basic club rankings stay free.</p></div>}
    </>
  );
}

function ClubBoardCard({ result, period, viewerId, expanded, href }: { result: BoardResult; period: LeaderboardPeriod; viewerId: number; expanded: boolean; href: string }) {
  const visible = result.rows.slice(0, expanded ? 25 : 5);
  const viewerOutside = result.viewerRow && !visible.some((row) => row.user_id === result.viewerRow!.user_id);
  return (
    <article className={`board-card tone-${result.definition.tone}${expanded ? " expanded" : ""}`}>
      <div className="board-card-heading"><div><h2>{result.definition.title}</h2><span>{result.definition.subtitle}</span></div><Pill tone={result.definition.tone}>{PERIOD_LABELS[period]}</Pill></div>
      {visible.length === 0 ? <p className="board-empty">No club loops this {period === "today" ? "day" : period === "week" ? "week" : "timeline"}. Either everyone is healthy, or nobody connected the app.</p> : (
        <div className="ranking-list">
          {visible.map((row) => <ClubRankRow key={row.user_id} row={row} result={result} current={row.user_id === viewerId} />)}
          {viewerOutside && <div className="your-position"><span>Your position</span><ClubRankRow row={result.viewerRow!} result={result} current /></div>}
        </div>
      )}
      {result.rows.length > 5 && <Link className="board-expand" href={href}>{expanded ? "Collapse board" : "View top 25"}</Link>}
    </article>
  );
}

function ClubRankRow({ row, result, current }: { row: BoardResult["rows"][number]; result: BoardResult; current: boolean }) {
  const above = row.rank > 1 ? result.rows[row.rank - 2] : null;
  const gap = above ? above.value - row.value : 0;
  return (
    <div className={`ranking-row${current ? " current" : ""}`}>
      <span className="ranking-rank">#{row.rank}</span><Avatar user={row} size={34} />
      <span className="ranking-person"><Link href={`/profile/${row.username}`}>{current ? "You" : `@${row.username}`}</Link>{row.display_name && <small>{row.display_name}</small>}</span>
      <span className="ranking-value"><strong>{formatBoardValue(row.value, result.definition)}</strong>{current && above && gap > 0 && <small>{formatBoardValue(gap, result.definition)} behind #{above.rank}</small>}</span>
    </div>
  );
}
