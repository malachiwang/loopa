import { NextResponse } from "next/server";
import { currentUser } from "../../../lib/auth";
import { resetUserAppearance, saveUserAppearance } from "../../../lib/appearance";

export async function POST(request: Request) {
  const user = await currentUser();
  if (!user) return NextResponse.json({ error: "Not signed in." }, { status: 401 });
  try {
    const raw: unknown = await request.json();
    if (!raw || typeof raw !== "object" || Array.isArray(raw)) throw new Error("Invalid appearance payload");
    const body = raw as Record<string, unknown>;
    const appearance = body.action === "reset"
      ? resetUserAppearance(user.id)
      : saveUserAppearance(user.id, {
          mode: body.mode,
          theme_preset: body.theme_preset,
          accent: body.accent,
          motion: body.motion,
          background: body.background,
        });
    return NextResponse.json({ appearance });
  } catch {
    return NextResponse.json({ error: "Could not save appearance." }, { status: 400 });
  }
}
