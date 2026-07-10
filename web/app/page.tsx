import Link from "next/link";

export default function Home() {
  return (
    <>
      <h1>Loopa</h1>
      <p className="tagline">reverse Strava for engineers</p>

      <p>
        Track AI coding completions.
        <br />
        Play your victory sound.
        <br />
        Climb goofy leaderboards.
      </p>

      <p>
        <Link href="/#download">Get the Mac app</Link> · <Link href="/leaderboard">See the leaderboard</Link>
      </p>

      <div className="panel">
        <strong>How it works</strong>
        <ol className="steps">
          <li>Claude Code, Codex, Gemini CLI, or Grok finishes a run.</li>
          <li>Loopa plays your victory sound. It keeps looping until you stop it. That&apos;s the joke.</li>
          <li>The ticket counts. Another run while the music plays? Also counts. Music doesn&apos;t restart.</li>
          <li>Sign in (optional) and your completion stats land here.</li>
        </ol>
      </div>

      <h2 id="download">Download</h2>
      <p>
        Loopa is a native Mac menu-bar app. Build it from source (Apple Silicon or Intel, macOS 13+):
      </p>
      <pre>{`git clone <this repo> loopa && cd loopa
swift build -c release
.build/release/loopa`}</pre>
      <p className="muted small">
        The full setup guide — hook installation for each coding tool included — is in the repo README.
      </p>

      <h2>Privacy</h2>
      <p className="muted">
        Loopa never uploads your code, prompts, repository contents, raw local file paths, or selected audio
        files. If you sign in, Loopa syncs lightweight completion stats and event metadata — event IDs, tool
        names, event names, timestamps — for profiles and leaderboards. Signed out, nothing leaves your machine.
      </p>
    </>
  );
}
