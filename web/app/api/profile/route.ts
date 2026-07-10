import { NextResponse } from "next/server";
import { setPasswordHash, updateFlags, updateProfile, VISIBILITIES, type FlagKey } from "../../../lib/db";
import { currentUser, hashPassword } from "../../../lib/auth";

export async function POST(req: Request) {
  const user = await currentUser();
  if (!user) return NextResponse.json({ error: "Not signed in" }, { status: 401 });

  let body: Record<string, unknown>;
  try {
    body = await req.json();
  } catch {
    return NextResponse.json({ error: "Expected JSON body" }, { status: 400 });
  }

  const fields: { display_name?: string | null; bio?: string | null; visibility?: string } = {};
  if (body.display_name !== undefined) {
    fields.display_name = typeof body.display_name === "string" ? body.display_name.trim().slice(0, 48) || null : null;
  }
  if (body.bio !== undefined) {
    fields.bio = typeof body.bio === "string" ? body.bio.trim().slice(0, 280) || null : null;
  }
  if (typeof body.visibility === "string" && VISIBILITIES.includes(body.visibility)) {
    fields.visibility = body.visibility;
  }
  updateProfile(user.id, fields);

  const flagKeys: FlagKey[] = ["show_ratings", "show_badges", "show_usage", "show_breakdown", "on_leaderboards", "on_chaos_boards"];
  const flags: Partial<Record<FlagKey, boolean>> = {};
  for (const key of flagKeys) {
    if (typeof body[key] === "boolean") flags[key] = body[key] as boolean;
  }
  updateFlags(user.id, flags);

  if (typeof body.password === "string" && body.password.length > 0) {
    if (body.password.length < 4) {
      return NextResponse.json({ error: "Password must be at least 4 characters" }, { status: 400 });
    }
    setPasswordHash(user.id, hashPassword(body.password));
  }

  return NextResponse.json({ ok: true });
}
