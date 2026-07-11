import { NextResponse } from "next/server";
import { createUser, evaluateBadges } from "../../../../lib/db";
import { hashPassword, SESSION_COOKIE, USERNAME_PATTERN } from "../../../../lib/auth";

export async function POST(req: Request) {
  let body: { username?: string; display_name?: string; bio?: string; password?: string; email?: string };
  try {
    body = await req.json();
  } catch {
    return NextResponse.json({ error: "Expected JSON body" }, { status: 400 });
  }

  const username = (body.username ?? "").trim();
  if (!USERNAME_PATTERN.test(username)) {
    return NextResponse.json({ error: "Username must be 2-24 characters: letters, digits, _ or -" }, { status: 400 });
  }
  const password = body.password ?? "";
  if (password.length < 4) {
    return NextResponse.json({ error: "Password must be at least 4 characters (dev mode is lenient, not absent)" }, { status: 400 });
  }
  const displayName = (body.display_name ?? "").trim().slice(0, 48) || null;
  const bio = (body.bio ?? "").trim().slice(0, 280) || null;
  const email = (body.email ?? "").trim().toLowerCase().slice(0, 120) || null;
  if (email && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    return NextResponse.json({ error: "That doesn't look like an email" }, { status: 400 });
  }

  const user = createUser(username, displayName, bio, hashPassword(password), email);
  if (!user) {
    return NextResponse.json({ error: "That username (or email) is already taken" }, { status: 409 });
  }
  evaluateBadges(user); // no-op with zero events, but keeps the path uniform

  const res = NextResponse.json({ username: user.username });
  res.cookies.set(SESSION_COOKIE, user.token, {
    httpOnly: true,
    sameSite: "lax",
    path: "/",
    maxAge: 60 * 60 * 24 * 365,
  });
  return res;
}
