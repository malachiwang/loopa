import { NextResponse } from "next/server";
import { currentUser } from "../../../../lib/auth";
import {
  ClubError,
  createInvite,
  leaveClub,
  removeClubMember,
  revokeInvite,
  setClubMemberRole,
} from "../../../../lib/clubs";

export async function POST(request: Request, { params }: { params: Promise<{ slug: string }> }) {
  const user = await currentUser();
  if (!user) return NextResponse.json({ error: "Not signed in." }, { status: 401 });
  const { slug } = await params;
  try {
    const body = await request.json() as { action?: string; inviteId?: number; memberId?: number; role?: string };
    switch (body.action) {
      case "create-invite":
        return NextResponse.json({ inviteCode: createInvite(slug, user.id, false) });
      case "regenerate-invite":
        return NextResponse.json({ inviteCode: createInvite(slug, user.id, true) });
      case "revoke-invite":
        if (!Number.isInteger(body.inviteId)) throw new ClubError("Missing invite.");
        revokeInvite(slug, user.id, body.inviteId!);
        return NextResponse.json({ ok: true });
      case "leave":
        leaveClub(slug, user.id);
        return NextResponse.json({ ok: true });
      case "remove-member":
        if (!Number.isInteger(body.memberId)) throw new ClubError("Missing member.");
        removeClubMember(slug, user.id, body.memberId!);
        return NextResponse.json({ ok: true });
      case "set-role":
        if (!Number.isInteger(body.memberId) || (body.role !== "admin" && body.role !== "member")) {
          throw new ClubError("Choose a valid member role.");
        }
        setClubMemberRole(slug, user.id, body.memberId!, body.role);
        return NextResponse.json({ ok: true });
      default:
        throw new ClubError("Unknown club action.");
    }
  } catch (error) {
    if (error instanceof ClubError) return NextResponse.json({ error: error.message }, { status: error.status });
    return NextResponse.json({ error: "Club action failed." }, { status: 500 });
  }
}
