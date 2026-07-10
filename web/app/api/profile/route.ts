import { NextResponse } from "next/server";
import { updateProfile, VISIBILITIES } from "../../../lib/db";
import { currentUser } from "../../../lib/auth";

export async function POST(req: Request) {
  const user = await currentUser();
  if (!user) return NextResponse.json({ error: "Not signed in" }, { status: 401 });

  let body: { display_name?: unknown; bio?: unknown; visibility?: unknown };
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
  return NextResponse.json({ ok: true });
}
