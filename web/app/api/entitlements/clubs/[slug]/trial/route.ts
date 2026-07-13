import { NextResponse } from "next/server";
import { currentUser } from "../../../../../../lib/auth";
import { clubBySlug } from "../../../../../../lib/clubs";
import { EntitlementError, startClubPlusTrial } from "../../../../../../lib/entitlements";
import { convertUpgradePrompt } from "../../../../../../lib/upgrade-prompts";

export async function POST(request: Request, { params }: { params: Promise<{ slug: string }> }) {
  const user = await currentUser();
  if (!user) return NextResponse.json({ error: "Not signed in." }, { status: 401 });
  const { slug } = await params;
  const club = clubBySlug(slug);
  if (!club) return NextResponse.json({ error: "Club not found." }, { status: 404 });
  try {
    const body = await request.json().catch(() => ({})) as { promptId?: string };
    const entitlements = startClubPlusTrial(club.id, user.id);
    if (body.promptId) convertUpgradePrompt(user.id, body.promptId);
    return NextResponse.json({ entitlements });
  } catch (error) {
    if (error instanceof EntitlementError) return NextResponse.json({ error: error.message }, { status: error.status });
    return NextResponse.json({ error: "Could not start the Club Plus trial." }, { status: 500 });
  }
}
