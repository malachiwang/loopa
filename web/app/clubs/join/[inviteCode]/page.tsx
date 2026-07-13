import Link from "next/link";
import { redirect } from "next/navigation";
import { currentUser } from "../../../../lib/auth";
import { previewInvite } from "../../../../lib/clubs";
import { Panel, Pill } from "../../../../components/ui";
import { JoinClubButton } from "./join-button";

export const dynamic = "force-dynamic";

export default async function JoinClubPage({ params }: { params: Promise<{ inviteCode: string }> }) {
  const { inviteCode } = await params;
  const user = await currentUser();
  if (!user) redirect(`/login?next=${encodeURIComponent(`/clubs/join/${inviteCode}`)}`);
  const preview = previewInvite(inviteCode, user.id);
  if (!preview || !preview.valid) {
    return <Panel className="club-join-card"><Pill tone="paused">Invite unavailable</Pill><h1>This invite is invalid or expired.</h1><p className="muted">Ask a club owner or admin for a fresh link.</p><Link className="cta secondary" href="/clubs">Back to clubs</Link></Panel>;
  }
  return (
    <Panel className="club-join-card">
      <span className="club-mark large" aria-hidden="true">{preview.club.name.slice(0, 2).toUpperCase()}</span>
      <Pill tone="idle">Private club</Pill>
      <h1>{preview.club.name}</h1>
      <p className="muted">{preview.club.description || "A private Loopa leaderboard room."}</p>
      <p className="small">{preview.member_count} member{preview.member_count === 1 ? "" : "s"}</p>
      <p className="club-privacy-note">Joining shows your eligible Loopa stats to members of this club. Club leaderboards remain visible only to members.</p>
      {preview.already_member ? (
        <><p>You’re already in this club.</p><Link className="cta" href={`/clubs/${preview.club.slug}`}>Open club</Link></>
      ) : <JoinClubButton inviteCode={inviteCode} />}
    </Panel>
  );
}
