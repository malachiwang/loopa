import Link from "next/link";
import { currentUser } from "../lib/auth";

export default async function Home() {
  const user = await currentUser();
  return (
    <>
      <h1>Loopa</h1>
      <p className="tagline">reverse Strava for engineers</p>

      <p style={{ maxWidth: 460 }}>
        Track coding-agent completions.
        <br />
        Play your victory sound.
        <br />
        Compare stats with friends.
      </p>

      <p className="row" style={{ marginTop: "1.2rem" }}>
        <Link className="cta" href="/download">
          Download for macOS
        </Link>
        <Link className="cta secondary" href="/leaderboard">
          View leaderboard
        </Link>
        {user && (
          <Link className="cta secondary" href="/dashboard">
            Your dashboard
          </Link>
        )}
      </p>

      <h2>How it works</h2>
      <div className="panel">
        <ol className="steps">
          <li>Claude Code, Codex, Gemini CLI, or Grok finishes a run and pings the Loopa menu-bar app.</li>
          <li>Your victory sound plays. It loops until you stop it. That&apos;s the whole joke.</li>
          <li>
            Loopa counts tickets, loops, victory noise — and how long you left the agent hanging on permission
            prompts.
          </li>
          <li>Sign in (optional) and your stats land on the dashboard, your profile, and some goofy leaderboards.</li>
        </ol>
      </div>

      <h2>Privacy, short version</h2>
      <p className="muted small" style={{ maxWidth: 620 }}>
        Loopa never uploads code, prompts, outputs, repository contents, file paths, or audio files. Signed out,
        it makes zero network requests. Signed in, it syncs event metadata and counters. Full text:{" "}
        <Link href="/privacy">privacy policy</Link>.
      </p>
    </>
  );
}
