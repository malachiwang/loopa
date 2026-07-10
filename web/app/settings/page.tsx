import Link from "next/link";
import { redirect } from "next/navigation";
import { currentUser } from "../../lib/auth";
import { LogoutButton, ProfileForm, TokenPanel } from "./settings-forms";

export const dynamic = "force-dynamic";

export default async function SettingsPage() {
  const user = await currentUser();
  if (!user) redirect("/login");

  return (
    <>
      <h1>Settings</h1>
      <p className="muted small">
        Signed in as <Link href={`/profile/${user.username}`}>@{user.username}</Link>
      </p>

      <h2>Account</h2>
      <div className="panel">
        <ProfileForm
          initialDisplayName={user.display_name ?? ""}
          initialBio={user.bio ?? ""}
          initialVisibility={user.visibility}
        />
      </div>

      <h2>Connect the Mac app</h2>
      <div className="panel">
        <TokenPanel token={user.token} />
      </div>

      <h2>Sound &amp; playback</h2>
      <div className="panel">
        <p className="muted small" style={{ marginTop: 0 }}>
          Sound is configured locally, in the Mac app&apos;s menu-bar popover — source (built-in ping, local file,
          folder playlist), shuffle/repeat, volume, and playback mode (Completion, Reverse, Permission alarm).
          The website deliberately can&apos;t change what plays on your machine.
        </p>
        <p className="muted small" style={{ marginBottom: 0 }}>
          Music providers are separate from your account: Apple Music is coming later, Spotify is future work.
          Neither is a sign-in method.
        </p>
      </div>

      <h2>Agent hooks</h2>
      <div className="panel">
        <p className="muted small" style={{ marginTop: 0, marginBottom: 0 }}>
          Hooks for Claude Code, Codex, Gemini CLI, and Grok are installed and tested from the Mac app (popover →
          Coding tools), or via <code>loopa install-hook</code> / <code>loopa test-hook</code>. Their live status is
          detected on your machine, so it lives there — the website can&apos;t see your local config, on purpose.
        </p>
      </div>

      <h2>Activity &amp; privacy</h2>
      <div className="panel">
        <p className="muted small" style={{ marginTop: 0 }}>
          Profile visibility (above) controls leaderboards and the activity feed: <strong>public</strong> shows your
          stats everywhere, <strong>friends</strong> limits them to accepted friends, <strong>private</strong> hides
          them from everyone but you.
        </p>
        <p className="muted small">
          Sync itself is opt-in from the app — sign out there and nothing leaves your machine. What syncs and what
          never syncs: <Link href="/privacy">privacy policy</Link>.
        </p>
        <p className="faint small" style={{ marginBottom: 0 }}>
          Account/data deletion isn&apos;t self-serve yet (dev-mode limitation) — for now, delete
          <code> web/data/loopa.db</code> on whoever runs the server, or ask them nicely.
        </p>
      </div>

      <h2>Advanced</h2>
      <div className="panel">
        <p className="muted small" style={{ marginTop: 0 }}>
          Local data export: everything the app knows is already yours, in{" "}
          <code>~/Library/Application Support/Loopa/</code> (state.json, events.json). Reset the local session from
          the popover; clear queued sync events by deleting events.json while the app is closed.
        </p>
        <LogoutButton />
      </div>
    </>
  );
}
