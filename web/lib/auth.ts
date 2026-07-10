// Dev-mode auth: pick a username, get a session cookie and an API token.
// No passwords, no email — this is a local leaderboard toy, not a bank.
// Documented in the README; a real deployment would swap in proper auth.
import { cookies } from "next/headers";
import { userByToken, type User } from "./db";

export const SESSION_COOKIE = "loopa_session";

export async function currentUser(): Promise<User | null> {
  const store = await cookies();
  const token = store.get(SESSION_COOKIE)?.value;
  if (!token) return null;
  return userByToken(token);
}

export function bearerToken(req: Request): string | null {
  const header = req.headers.get("authorization") ?? "";
  const match = header.match(/^Bearer\s+(.+)$/i);
  return match ? match[1].trim() : null;
}

export const USERNAME_PATTERN = /^[a-zA-Z0-9_-]{2,24}$/;
