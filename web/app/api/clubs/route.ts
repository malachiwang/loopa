import { NextResponse } from "next/server";
import { currentUser } from "../../../lib/auth";
import { ClubError, createClub } from "../../../lib/clubs";

export async function POST(request: Request) {
  const user = await currentUser();
  if (!user) return NextResponse.json({ error: "Not signed in." }, { status: 401 });
  try {
    const body = await request.json();
    const club = createClub(user.id, body);
    return NextResponse.json({ club: { slug: club.slug, name: club.name } }, { status: 201 });
  } catch (error) {
    if (error instanceof ClubError) return NextResponse.json({ error: error.message }, { status: error.status });
    return NextResponse.json({ error: "Could not create the club." }, { status: 500 });
  }
}
