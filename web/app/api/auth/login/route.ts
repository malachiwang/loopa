import { NextResponse } from "next/server";
import { userByEmail, userByToken, userByUsername } from "../../../../lib/db";
import { SESSION_COOKIE, verifyPassword } from "../../../../lib/auth";

// Sign in with username + password, or (for pre-v0.4 dev accounts that have
// no password, and for the Mac app's token) with an access token.
export async function POST(req: Request) {
  let body: { username?: string; password?: string; token?: string };
  try {
    body = await req.json();
  } catch {
    return NextResponse.json({ error: "Expected JSON body" }, { status: 400 });
  }

  let user = null;
  if (body.token) {
    user = userByToken(body.token.trim());
    if (!user) {
      return NextResponse.json({ error: "That access token doesn't match any account" }, { status: 401 });
    }
  } else {
    const handle = (body.username ?? "").trim();
    const candidate = userByUsername(handle) ?? userByEmail(handle);
    if (!candidate) {
      return NextResponse.json({ error: "No account with that username" }, { status: 401 });
    }
    if (!candidate.password_hash) {
      return NextResponse.json(
        { error: "This account predates passwords. Sign in with your access token (the one the Mac app uses), then set a password in Settings." },
        { status: 401 }
      );
    }
    if (!verifyPassword(body.password ?? "", candidate.password_hash)) {
      return NextResponse.json({ error: "Wrong password" }, { status: 401 });
    }
    user = candidate;
  }

  const res = NextResponse.json({ username: user.username });
  res.cookies.set(SESSION_COOKIE, user.token, {
    httpOnly: true,
    sameSite: "lax",
    path: "/",
    maxAge: 60 * 60 * 24 * 365,
  });
  return res;
}
