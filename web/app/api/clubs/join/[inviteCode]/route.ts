import { NextResponse } from "next/server";
import { currentUser } from "../../../../../lib/auth";
import { ClubError, joinClubByInvite } from "../../../../../lib/clubs";

export async function POST(_request: Request, { params }: { params: Promise<{ inviteCode: string }> }) {
  const user = await currentUser();
  if (!user) return NextResponse.json({ error: "Not signed in." }, { status: 401 });
  const { inviteCode } = await params;
  try {
    const club = joinClubByInvite(inviteCode, user.id);
    return NextResponse.json({ club: { slug: club.slug } });
  } catch (error) {
    if (error instanceof ClubError) return NextResponse.json({ error: error.message }, { status: error.status });
    return NextResponse.json({ error: "Could not join the club." }, { status: 500 });
  }
}
