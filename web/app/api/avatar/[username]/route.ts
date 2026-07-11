import { NextResponse } from "next/server";
import { readFileSync } from "node:fs";
import path from "node:path";
import { userByUsername } from "../../../../lib/db";

const CONTENT_TYPES: Record<string, string> = {
  png: "image/png",
  jpg: "image/jpeg",
  webp: "image/webp",
};

export async function GET(_req: Request, { params }: { params: Promise<{ username: string }> }) {
  const { username } = await params;
  const user = userByUsername(username);
  if (!user?.avatar_ext) {
    return NextResponse.json({ error: "No avatar" }, { status: 404 });
  }
  try {
    const file = readFileSync(path.join(process.cwd(), "data", "avatars", `${user.id}.${user.avatar_ext}`));
    return new NextResponse(new Uint8Array(file), {
      headers: {
        "Content-Type": CONTENT_TYPES[user.avatar_ext] ?? "application/octet-stream",
        "Cache-Control": "private, max-age=300",
      },
    });
  } catch {
    return NextResponse.json({ error: "No avatar" }, { status: 404 });
  }
}
