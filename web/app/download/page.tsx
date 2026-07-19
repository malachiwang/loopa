import Link from "next/link";
import { findDmg } from "../../lib/dmg";
import { Panel, Pill } from "../../components/ui";

export const dynamic = "force-dynamic";

/// The real setup page: what you're installing, what it will ask for, and
/// what to do in the first five minutes. No fake screenshots, no fake steps —
/// this mirrors the actual first-run flow in the widget.
export default function DownloadPage() {
  const dmg = findDmg();

  return (
    <>
      <h1>Download Loopa for macOS</h1>
      <p className="tagline">reverse Strava for engineers</p>
      <p className="muted small" style={{ maxWidth: 560 }}>
        Loopa is a native menu-bar widget. It plays music when Claude Code, Codex, or Gemini CLI
        finishes a run, waits on a permission prompt, or starts working — and the song loops until
        you stop it. The website you&apos;re on is just the scoreboard.
      </p>

      <Panel>
        {dmg ? (
          <p className="row" style={{ margin: 0 }}>
            <a className="cta" href={dmg.href} download>
              Download Loopa.dmg
            </a>
            <Pill>Version {dmg.version}</Pill>
            <span className="faint small">macOS 13+ · Apple Silicon or Intel · no account needed</span>
          </p>
        ) : (
          <p className="row" style={{ margin: 0 }}>
            <span className="cta secondary" style={{ cursor: "default", opacity: 0.55 }}>
              Download unavailable in dev
            </span>
            <span className="faint small">
              Package one locally: <code>./scripts/package-dmg.sh --publish</code>
            </span>
          </p>
        )}
      </Panel>

      <h2>Setup, honestly</h2>
      <Panel>
        <ol className="steps" style={{ margin: 0 }}>
          <li>
            Open the DMG and drag Loopa into Applications. It&apos;s an unsigned development build, so
            the first launch is right-click → Open, once. macOS will side-eye you; proceed.
          </li>
          <li>
            Look for the <strong>music-note icon in your menu bar</strong> — Loopa lives there, not in
            the Dock. First launch opens a three-step setup in the widget itself.
          </li>
          <li>
            <strong>Connect an agent.</strong> Claude Code and Codex connect with one click (Loopa
            edits their config for you and keeps a timestamped backup; no Terminal). Gemini CLI is a
            copy-paste snippet for your shell profile. The widget then shows when Loopa actually{" "}
            <em>hears</em> from an agent — installed and verified are different things, and it tells
            you which one you have.
          </li>
          <li>
            <strong>Pick sounds</strong> for Done, Paused, and Working. Two synthesized pings come
            built in; your own files, a folder playlist, or Spotify all work. Hit Simulate to hear
            exactly what a finished run will sound like — simulations aren&apos;t counted in your stats.
          </li>
        </ol>
      </Panel>

      <h2>Music sources</h2>
      <Panel>
        <ul className="steps" style={{ margin: 0, listStyle: "disc" }}>
          <li>
            <strong>Built-in pings</strong> — zero setup, zero copyright, synthesized on your Mac.
          </li>
          <li>
            <strong>Local files &amp; folder playlists</strong> — your library, your questionable taste.
            If a file goes missing, Loopa says so and falls back to the ping instead of going silent.
          </li>
          <li>
            <strong>Spotify (optional)</strong> — connect in your browser; Loopa never sees your
            password and stores its authorization in the macOS Keychain. Web playback control needs
            Spotify Premium; with the Spotify desktop app installed, Loopa can control it directly as
            a fallback.
          </li>
        </ul>
      </Panel>

      <h2>What Loopa will ask for</h2>
      <Panel>
        <ul className="steps" style={{ margin: 0, listStyle: "disc" }}>
          <li>
            <strong>Automation permission</strong> — only if you use Spotify via the desktop app.
            macOS asks once, because Loopa controls the Spotify app (play, pause, its volume — never
            your system volume).
          </li>
          <li>
            <strong>Notifications</strong> — optional, off-switch in the widget footer.
          </li>
          <li>
            <strong>Agent config edits</strong> — connecting Claude Code or Codex edits{" "}
            <code>~/.claude/settings.json</code> or <code>~/.codex/config.toml</code>, with a backup
            saved next to the file every time. Uninstall from the same card removes only Loopa&apos;s
            entries.
          </li>
        </ul>
        <p className="faint small" style={{ margin: "0.8rem 0 0" }}>
          Loopa never uploads code, prompts, file paths, or anything about what you built. Signed
          out, it makes zero network requests. <Link href="/privacy">The whole policy</Link> is short.
        </p>
      </Panel>

      <h2>Then what?</h2>
      <p className="muted small" style={{ maxWidth: 560 }}>
        Work normally. When an agent finishes, your Done sound starts and loops until you press Stop
        Music — that&apos;s the product. Another run finishing mid-song doesn&apos;t restart it; it just
        counts. When you want the damage quantified, <Link href="/login">sign in</Link> and check the{" "}
        <Link href="/leaderboard">leaderboard</Link>.
      </p>
    </>
  );
}
