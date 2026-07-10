import Link from "next/link";
import { readdirSync } from "node:fs";
import path from "node:path";
import { currentUser } from "../lib/auth";

export const dynamic = "force-dynamic";

/// Looks for a packaged DMG under web/public/downloads (put there by
/// `./scripts/package-dmg.sh --publish`). No artifact, no live button.
function findDmg(): { href: string; version: string } | null {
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

export default async function Home() {
  const user = await currentUser();
  const dmg = findDmg();

  return (
    <>
      <h1>Loopa</h1>
      <p className="tagline">reverse Strava for engineers</p>

      <p style={{ maxWidth: 460 }}>
        Track coding-agent completions.
        <br />
        Play your victory sound.
        <br />
        Compare goofy stats with friends.
      </p>

      <p className="row" style={{ marginTop: "1.2rem" }}>
        <a className="cta" href="#download">
          Download for macOS
        </a>
        <Link className="cta secondary" href="/leaderboard">
          View leaderboard
        </Link>
        {user && (
          <Link className="cta secondary" href="/dashboard">
            Your dashboard
          </Link>
        )}
      </p>

      <h2>What it counts</h2>
      <div className="kpis" style={{ maxWidth: 640 }}>
        <div className="kpi">
          <div className="label">Tickets completed</div>
          <div className="value">42</div>
          <div className="sub">agents finished, you took credit</div>
        </div>
        <div className="kpi">
          <div className="label">Permission idle</div>
          <div className="value">24m</div>
          <div className="sub">the agent waited on you</div>
        </div>
        <div className="kpi">
          <div className="label">Loops endured</div>
          <div className="value">89</div>
          <div className="sub">the song kept going</div>
        </div>
        <div className="kpi">
          <div className="label">Victory noise</div>
          <div className="value">2h 14m</div>
          <div className="sub">dedication, not productivity</div>
        </div>
      </div>
      <p className="faint small">Example numbers. Yours will be worse in more interesting ways.</p>

      <h2>How it works</h2>
      <div className="panel">
        <ol className="steps" style={{ margin: 0 }}>
          <li>Install the menu-bar app.</li>
          <li>Connect Claude Code, Codex, Gemini CLI, or Grok — one click per tool, from the popover.</li>
          <li>Agents finish work; your victory sound loops until you stop it; Loopa counts everything.</li>
          <li>Sign in (optional) for the dashboard, badges, archetypes, and leaderboards.</li>
        </ol>
      </div>

      <h2 id="download">Download Loopa for macOS</h2>
      <div className="panel">
        <p className="muted small" style={{ marginTop: 0 }}>
          Native menu-bar app. Requires macOS 13+, Apple Silicon or Intel.
        </p>
        {dmg ? (
          <p className="row" style={{ marginBottom: 0 }}>
            <a className="cta" href={dmg.href} download>
              Download Loopa.dmg
            </a>
            <span className="pill">Version {dmg.version}</span>
            <span className="faint small">Unsigned dev build — macOS will ask once before first open.</span>
          </p>
        ) : (
          <p className="row" style={{ marginBottom: 0 }}>
            <span className="cta secondary" style={{ cursor: "default", opacity: 0.55 }}>
              Download unavailable in dev
            </span>
            <span className="faint small">
              Package one locally: <code>./scripts/package-dmg.sh --publish</code>
            </span>
          </p>
        )}
      </div>

      <h2>Privacy, short version</h2>
      <p className="muted small" style={{ maxWidth: 620 }}>
        Loopa never uploads code, prompts, outputs, repository contents, file paths, or audio files. Signed out, it
        makes zero network requests. Signed in, it syncs event metadata and counters — and you control what&apos;s
        public. Full text: <Link href="/privacy">privacy policy</Link>.
      </p>
    </>
  );
}
