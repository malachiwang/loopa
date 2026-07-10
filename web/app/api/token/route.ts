import { NextResponse } from "next/server";
import { regenerateToken } from "../../../lib/db";
import { currentUser, SESSION_COOKIE } from "../../../lib/auth";

// Regenerates the app token (and session cookie). The old token stops working
// everywhere, including a signed-in Mac app.
export async function POST() {
  const user = await currentUser();
  if (!user) return NextResponse.json({ error: "Not signed in" }, { status: 401 });
  const token = regenerateToken(user.id);
  const res = NextResponse.json({ token });
  res.cookies.set(SESSION_COOKIE, token, {
    httpOnly: true,
    sameSite: "lax",
    path: "/",
    maxAge: 60 * 60 * 24 * 365,
  });
  return res;
}
