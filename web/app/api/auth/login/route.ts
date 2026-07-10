import { NextResponse } from "next/server";
import { getOrCreateUser } from "../../../../lib/db";
import { SESSION_COOKIE, USERNAME_PATTERN } from "../../../../lib/auth";

// Dev-mode sign-in: a username is an account. See README ("Website accounts").
export async function POST(req: Request) {
  let body: { username?: string; display_name?: string };
  try {
    body = await req.json();
  } catch {
    return NextResponse.json({ error: "Expected JSON body" }, { status: 400 });
  }
  const username = (body.username ?? "").trim();
  if (!USERNAME_PATTERN.test(username)) {
    return NextResponse.json(
      { error: "Username must be 2-24 characters: letters, digits, _ or -" },
      { status: 400 }
    );
  }
  const displayName = (body.display_name ?? "").trim().slice(0, 48) || null;
  const user = getOrCreateUser(username, displayName);

  const res = NextResponse.json({ username: user.username, token: user.token });
  res.cookies.set(SESSION_COOKIE, user.token, {
    httpOnly: true,
    sameSite: "lax",
    path: "/",
    maxAge: 60 * 60 * 24 * 365,
  });
  return res;
}
