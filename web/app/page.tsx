import Link from "next/link";
import { readdirSync } from "node:fs";
import path from "node:path";
import { currentUser } from "../lib/auth";
import { WidgetDemo } from "../components/widget-demo";
import { HeroSection } from "../components/hero-loop-field";
import { MagneticCard } from "../components/magnetic-card";
import { Panel, Pill } from "../components/ui";

export const dynamic = "force-dynamic";

/// A packaged DMG under web/public/downloads (via `./scripts/package-dmg.sh
/// --publish`) makes the download button live. No artifact, no live button.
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
      <HeroSection>
        <div className="split" style={{ alignItems: "center" }}>
          <div>
            <h1 style={{ fontSize: "1.8rem" }}>Loopa</h1>
            <p className="tagline">reverse Strava for engineers</p>
            <p style={{ maxWidth: 400, fontSize: "1.02rem" }}>
              Play music when your coding agent finishes.
              <br />
              Track the damage later.
            </p>
            <p className="row" style={{ marginTop: "1.1rem" }}>
              <a className="cta" href="#download">
                Download for macOS
              </a>
              <Link className="cta secondary" href="/leaderboard">
                View leaderboard
              </Link>
              {user && (
                <Link className="cta secondary" href="/dashboard">
                  Dashboard
                </Link>
              )}
            </p>
          </div>
          <MagneticCard fit>
            <WidgetDemo />
          </MagneticCard>
        </div>
      </HeroSection>

      <h2>How it works</h2>
      <Panel>
        <ol className="steps" style={{ margin: 0 }}>
          <li>Install the menu-bar widget. It works immediately — Loopa Ping comes built in.</li>
          <li>Pick what plays when agents are <strong>Done</strong>, <strong>Paused</strong> on a permission prompt, or <strong>Working</strong>. Your files, your folders, your questionable taste.</li>
          <li>Connect Claude Code, Codex, Gemini CLI, or Grok — one click per tool, from the widget.</li>
          <li>The song loops until you stop it. Another ticket lands mid-song? It keeps playing. That&apos;s the feature.</li>
          <li>Sign in later, if you want the gremlin stats: idle time, badges, archetypes, leaderboards.</li>
        </ol>
      </Panel>

      <h2 id="download">Download Loopa for macOS</h2>
      <MagneticCard>
      <Panel>
        <p className="muted small" style={{ marginTop: 0 }}>
          Native menu-bar app. Requires macOS 13+, Apple Silicon or Intel. No account needed.
        </p>
        {dmg ? (
          <p className="row" style={{ marginBottom: 0 }}>
            <a className="cta" href={dmg.href} download>
              Download Loopa.dmg
            </a>
            <Pill>Version {dmg.version}</Pill>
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
      </Panel>
      </MagneticCard>

      <h2>Privacy, short version</h2>
      <p className="muted small" style={{ maxWidth: 620 }}>
        Loopa never uploads code, prompts, outputs, repository contents, file paths, or audio files. Signed out, it
        makes zero network requests. Signed in, it syncs event metadata and counters — and you control what&apos;s
        public. Full text: <Link href="/privacy">privacy policy</Link>.
      </p>
    </>
  );
}
