import Link from "next/link";

export const dynamic = "force-dynamic";

export default function DownloadPage() {
  return (
    <>
      <h1>Download Loopa for macOS</h1>
      <p className="muted small">Native menu-bar app. Requires macOS 13 or later, Apple Silicon or Intel.</p>

      <div className="panel">
        <p className="row" style={{ marginTop: 0 }}>
          <span className="cta secondary" style={{ cursor: "default", opacity: 0.6 }}>
            Download .dmg — coming soon
          </span>
          <span className="pill">Version 0.3.0 (dev)</span>
        </p>
        <p className="muted small" style={{ marginBottom: 0 }}>
          There is no hosted installer yet: the repository is private and the app isn&apos;t signed/notarized. No
          fake button that downloads nothing — when a real artifact exists, it goes here.
        </p>
      </div>

      <h2>Build it yourself (repo access required)</h2>
      <p className="muted small">If you have access to the private repo, it&apos;s a two-minute build:</p>
      <pre>{`git clone <private repo> loopa && cd loopa
swift build -c release
.build/release/loopa          # run the menu-bar app directly

# or a double-clickable, dock-less app bundle:
./scripts/build-app.sh
open dist/Loopa.app`}</pre>
      <p className="muted small">
        Requires the Xcode Command Line Tools (<code>xcode-select --install</code>). Full setup — including hook
        installation for Claude Code, Codex, Gemini CLI, and Grok — is in the repo README.
      </p>

      <h2>What&apos;s planned for real distribution</h2>
      <div className="panel">
        <ol className="steps" style={{ margin: 0 }}>
          <li>Signed &amp; notarized app bundle.</li>
          <li>Hosted .dmg/.zip with a version history on this page.</li>
          <li>In-app update check (no silent auto-update).</li>
        </ol>
      </div>

      <p className="faint small">
        The app works fully offline and never needs an account. Accounts only exist for{" "}
        <Link href="/leaderboard">the goofy leaderboards</Link>.
      </p>
    </>
  );
}
