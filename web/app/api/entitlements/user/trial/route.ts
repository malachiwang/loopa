import { NextResponse } from "next/server";
import { currentUser } from "../../../../../lib/auth";
import { EntitlementError, startPlusTrial } from "../../../../../lib/entitlements";
import { convertUpgradePrompt } from "../../../../../lib/upgrade-prompts";

export async function POST(request: Request) {
  const user = await currentUser();
  if (!user) return NextResponse.json({ error: "Not signed in." }, { status: 401 });
  try {
    const body = await request.json().catch(() => ({})) as { promptId?: string };
    const entitlements = startPlusTrial(user.id);
    if (body.promptId) convertUpgradePrompt(user.id, body.promptId);
    return NextResponse.json({ entitlements });
  } catch (error) {
    if (error instanceof EntitlementError) return NextResponse.json({ error: error.message }, { status: error.status });
    return NextResponse.json({ error: "Could not start the Plus trial." }, { status: 500 });
  }
}
