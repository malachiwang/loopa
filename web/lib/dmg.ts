import { readdirSync, statSync } from "node:fs";
import path from "node:path";

export interface DmgInfo {
  href: string;
  version: string;
  sizeBytes: number;
  modifiedAt: string;
}

/// A packaged DMG under web/public/downloads (via `./scripts/package-dmg.sh
/// --publish`) makes download buttons live. No artifact, no live button —
/// and all displayed metadata comes from the real file, never invented.
export function findDmg(): DmgInfo | null {
  try {
    const dir = path.join(process.cwd(), "public", "downloads");
    const dmgs = readdirSync(dir)
      .filter((f) => /^Loopa-.+\.dmg$/.test(f))
      .sort()
      .reverse();
    if (dmgs.length === 0) return null;
    const version = dmgs[0].replace(/^Loopa-/, "").replace(/\.dmg$/, "");
    const stat = statSync(path.join(dir, dmgs[0]));
    return {
      href: `/downloads/${dmgs[0]}`,
      version,
      sizeBytes: stat.size,
      modifiedAt: stat.mtime.toISOString(),
    };
  } catch {
    return null;
  }
}

export function formatDmgSize(bytes: number): string {
  if (bytes >= 1024 * 1024) return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
  return `${Math.max(1, Math.round(bytes / 1024))} KB`;
}
