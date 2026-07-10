import { NextResponse } from "next/server";
import { userByToken } from "../../../lib/db";
import { bearerToken } from "../../../lib/auth";

// The desktop app validates its token here on sign-in.
export async function GET(req: Request) {
  const token = bearerToken(req);
  const user = token ? userByToken(token) : null;
  if (!user) {
    return NextResponse.json({ error: "Invalid or missing token" }, { status: 401 });
  }
  return NextResponse.json({ username: user.username, display_name: user.display_name });
}
