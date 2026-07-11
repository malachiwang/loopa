import Link from "next/link";

export default function PrivacyPage() {
  return (
    <>
      <h1>Privacy policy</h1>
      <p className="muted small">
        Plain-language product hygiene, not a legal fortress. Last updated July 2026.
      </p>

      <h2>What Loopa never uploads</h2>
      <div className="panel">
        <ol className="steps" style={{ margin: 0 }}>
          <li>Your code.</li>
          <li>Your prompts.</li>
          <li>Model outputs.</li>
          <li>Repository contents or repository names.</li>
          <li>Raw local file paths.</li>
          <li>Your selected audio files, or their paths or names.</li>
          <li>Shell history or commands (other than the Loopa hook command itself living in your local config).</li>
        </ol>
      </div>
      <p className="muted small">
        This isn&apos;t just policy — the sync payload and the server&apos;s database schema have no fields where any
        of that could go.
      </p>

      <h2>Sync is optional</h2>
      <p className="muted small" style={{ maxWidth: 640 }}>
        The Mac app is fully functional signed out, and makes zero network requests signed out. Signing in is the
        opt-in. Signing out stops all sync immediately; queued events stay on your machine.
      </p>

      <h2>What syncs when you sign in</h2>
      <div className="panel">
        <ol className="steps" style={{ margin: 0 }}>
          <li>Your username, display name, and bio (you typed them here).</li>
          <li>Event metadata: event IDs, tool/source (claude, codex, gemini, grok, manual), event type, event name, timestamps.</li>
          <li>Idle measurements: permission-wait and post-ticket idle durations. These are estimates.</li>
          <li>Aggregate counters: tickets, loops, victory-noise seconds, permission-prompt counts.</li>
          <li>Optional model name, only if a tool reports it safely. Loopa never guesses; missing means &quot;Unknown&quot;.</li>
          <li>Optional project alias, only if you explicitly set one. There is no way to sync a real project name by accident.</li>
        </ol>
      </div>

      <h2>Profile pictures</h2>
      <p className="muted small" style={{ maxWidth: 640 }}>
        Avatars are optional uploads (PNG/JPEG/WebP, 2 MB max, type-checked — no arbitrary files) and are shown
        wherever your profile is visible. Without one you get a generated album-cover default derived from your
        username. In this dev deployment uploads live on the server&apos;s disk; embedded image metadata (EXIF) is
        not currently stripped, so crop before uploading if that matters to you. Remove your avatar anytime in
        settings. Identity sign-in (Google/Apple/GitHub) is planned but not active; music providers (Apple Music,
        Spotify — later) are never identity providers and never see your account credentials.
      </p>

      <h2>Profiles, badges, ratings, archetypes</h2>
      <p className="muted small" style={{ maxWidth: 640 }}>
        Your profile may show your username, display name, bio, public stats, badges, an engineer rating, and an
        archetype. Ratings and archetypes are computed from your Loopa stats and exist for jokes — they are not a
        skill assessment and must not be treated as one. Every one of these is controllable in{" "}
        <Link href="/settings">settings</Link>: hide ratings, hide badges, hide the tool breakdown, or leave
        leaderboards (all of them, or just the chaos ones) entirely.
      </p>

      <h2>Visibility</h2>
      <p className="muted small" style={{ maxWidth: 640 }}>
        Your profile is public by default and can be set to friends-only or private in{" "}
        <Link href="/settings">settings</Link>. Leaderboards and the activity feed respect that setting — private
        profiles appear nowhere, friends-only stats are shown only to accepted friends, and leaderboards only
        include users who have opted in. Badge unlocks appear in the activity feed only if your badges are public.
        Usage/cost estimates are not public by default.
      </p>

      <h2>Usage &amp; cost stats are approximate</h2>
      <p className="muted small" style={{ maxWidth: 640 }}>
        Idle times are estimated from event timing. API-equivalent cost is shown only when model and token data
        actually exist — today they don&apos;t, so it says &quot;unavailable&quot; instead of inventing a number.
      </p>

      <h2>Deletion</h2>
      <p className="muted small" style={{ maxWidth: 640 }}>
        Current limitation, stated plainly: self-serve account deletion isn&apos;t built yet. In this dev-mode
        deployment your data lives in a single SQLite file controlled by whoever runs the server; ask them to
        remove your rows, or delete <code>web/data/loopa.db</code> if that&apos;s you. Local app data is always
        yours to delete at <code>~/Library/Application Support/Loopa/</code>.
      </p>
    </>
  );
}
