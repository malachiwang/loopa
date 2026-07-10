import { NextResponse } from "next/server";
import { evaluateBadges, removeFriend, respondFriendRequest, sendFriendRequest, userByUsername } from "../../../lib/db";
import { currentUser } from "../../../lib/auth";

export async function POST(req: Request) {
  const user = await currentUser();
  if (!user) return NextResponse.json({ error: "Not signed in" }, { status: 401 });

  let body: { action?: string; username?: string; id?: number; accept?: boolean };
  try {
    body = await req.json();
  } catch {
    return NextResponse.json({ error: "Expected JSON body" }, { status: 400 });
  }

  switch (body.action) {
    case "request": {
      const message = sendFriendRequest(user.id, (body.username ?? "").trim());
      return NextResponse.json({ message });
    }
    case "respond": {
      if (typeof body.id !== "number") return NextResponse.json({ error: "Missing id" }, { status: 400 });
      const message = respondFriendRequest(body.id, user.id, body.accept === true);
      if (body.accept === true) {
        // Social Looper can unlock for both sides.
        evaluateBadges(user);
      }
      return NextResponse.json({ message });
    }
    case "remove": {
      const message = removeFriend(user.id, (body.username ?? "").trim());
      return NextResponse.json({ message });
    }
    default:
      return NextResponse.json({ error: "Unknown action" }, { status: 400 });
  }
}
