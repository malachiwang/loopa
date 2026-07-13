import { NextResponse } from "next/server";
import { currentUser } from "../../../lib/auth";
import { dismissUpgradePrompt, markUpgradePromptSeen } from "../../../lib/upgrade-prompts";

export async function POST(request: Request) {
  const user = await currentUser();
  if (!user) return NextResponse.json({ error: "Not signed in." }, { status: 401 });
  try {
    const body = await request.json() as { action?: string; promptId?: string };
    const promptId = typeof body.promptId === "string" ? body.promptId.trim().slice(0, 120) : "";
    if (!promptId) return NextResponse.json({ error: "Missing prompt." }, { status: 400 });
    if (body.action === "seen") markUpgradePromptSeen(user.id, promptId);
    else if (body.action === "dismiss") dismissUpgradePrompt(user.id, promptId);
    else return NextResponse.json({ error: "Unknown prompt action." }, { status: 400 });
    return NextResponse.json({ ok: true });
  } catch {
    return NextResponse.json({ error: "Could not update the prompt." }, { status: 400 });
  }
}
