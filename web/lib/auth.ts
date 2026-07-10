// Dev-mode auth with a normal shape: username + password, scrypt-hashed,
// session cookie = API token. No email, no OAuth yet (Google/Apple sign-in is
// the plan for a real deployment; the data model doesn't care).
// Pre-v0.4 accounts have no password and sign in with their access token.
import { cookies } from "next/headers";
import crypto from "node:crypto";
import { userByToken, type User } from "./db";

export const SESSION_COOKIE = "loopa_session";

export function hashPassword(password: string): string {
  const salt = crypto.randomBytes(16).toString("hex");
  const hash = crypto.scryptSync(password, salt, 32).toString("hex");
  return `${salt}:${hash}`;
}

export function verifyPassword(password: string, stored: string | null): boolean {
  if (!stored) return false;
  const [salt, hash] = stored.split(":");
  if (!salt || !hash) return false;
  const candidate = crypto.scryptSync(password, salt, 32).toString("hex");
  try {
    return crypto.timingSafeEqual(Buffer.from(candidate, "hex"), Buffer.from(hash, "hex"));
  } catch {
    return false;
  }
}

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
