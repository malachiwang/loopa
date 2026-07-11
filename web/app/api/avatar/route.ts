import { NextResponse } from "next/server";
import { mkdirSync, rmSync, writeFileSync } from "node:fs";
import path from "node:path";
import { db } from "../../../lib/db";
import { currentUser } from "../../../lib/auth";

// Avatar uploads live in web/data/avatars/ (gitignored dev storage; a real
// deployment would move this to object storage — documented in the README).
// Type + size validation only; no arbitrary files. Metadata stripping would
// need an image re-encode dependency, so it's documented as a limitation
// rather than pretended.
const MAX_BYTES = 2 * 1024 * 1024;
const TYPES: Record<string, string> = {
  "image/png": "png",
  "image/jpeg": "jpg",
  "image/webp": "webp",
};

function avatarDir(): string {
  const dir = path.join(process.cwd(), "data", "avatars");
  mkdirSync(dir, { recursive: true });
  return dir;
}

function removeExisting(userId: number) {
  for (const ext of Object.values(TYPES)) {
    rmSync(path.join(avatarDir(), `${userId}.${ext}`), { force: true });
  }
}

export async function POST(req: Request) {
  const user = await currentUser();
  if (!user) return NextResponse.json({ error: "Not signed in" }, { status: 401 });

  const form = await req.formData().catch(() => null);
  const file = form?.get("file");
  if (!(file instanceof File)) {
    return NextResponse.json({ error: "Expected a file upload" }, { status: 400 });
  }
  const ext = TYPES[file.type];
  if (!ext) {
    return NextResponse.json({ error: "PNG, JPEG, or WebP only" }, { status: 400 });
  }
  if (file.size > MAX_BYTES) {
    return NextResponse.json({ error: "Max 2 MB" }, { status: 400 });
  }

  const bytes = Buffer.from(await file.arrayBuffer());
  removeExisting(user.id);
  writeFileSync(path.join(avatarDir(), `${user.id}.${ext}`), bytes);
  db().prepare("UPDATE users SET avatar_ext = ? WHERE id = ?").run(ext, user.id);
  return NextResponse.json({ ok: true });
}

export async function DELETE() {
  const user = await currentUser();
  if (!user) return NextResponse.json({ error: "Not signed in" }, { status: 401 });
  removeExisting(user.id);
  db().prepare("UPDATE users SET avatar_ext = NULL WHERE id = ?").run(user.id);
  return NextResponse.json({ ok: true });
}
