import { readdirSync } from "node:fs";
import path from "node:path";

/// A packaged DMG under web/public/downloads (via `./scripts/package-dmg.sh
/// --publish`) makes download buttons live. No artifact, no live button.
export function findDmg(): { href: string; version: string } | null {
  try {
    const dir = path.join(process.cwd(), "public", "downloads");
    const dmgs = readdirSync(dir)
      .filter((f) => /^Loopa-.+\.dmg$/.test(f))
      .sort()
      .reverse();
    if (dmgs.length === 0) return null;
    const version = dmgs[0].replace(/^Loopa-/, "").replace(/\.dmg$/, "");
    return { href: `/downloads/${dmgs[0]}`, version };
  } catch {
    return null;
  }
}
