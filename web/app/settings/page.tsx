import Link from "next/link";
import { redirect } from "next/navigation";
import { currentUser } from "../../lib/auth";
import { LogoutButton, PasswordForm, PersonalityForm, ProfileForm, TokenPanel } from "./settings-forms";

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
        <hr />
        <PasswordForm hasPassword={user.password_hash != null} />
      </div>

      <h2>Personality &amp; privacy</h2>
      <div className="panel">
        <p className="muted small" style={{ marginTop: 0 }}>
          Loopa ratings are for jokes, not performance reviews. Choose what the rest of the internet gets to laugh at.
        </p>
        <PersonalityForm
          initial={{
            show_ratings: user.show_ratings === 1,
            show_badges: user.show_badges === 1,
            show_breakdown: user.show_breakdown === 1,
            show_usage: user.show_usage === 1,
            on_leaderboards: user.on_leaderboards === 1,
            on_chaos_boards: user.on_chaos_boards === 1,
          }}
        />
        <hr />
        <p className="muted small" style={{ margin: 0 }}>
          Profile visibility (in Account above) is the outer gate: <strong>private</strong> hides everything from
          everyone; <strong>friends</strong> limits stats to accepted friends; the toggles here fine-tune what shows
          when someone can see you at all. Project aliases remain opt-in and default to nothing.
        </p>
      </div>

      <h2>Connect the Mac app</h2>
      <div className="panel">
        <TokenPanel token={user.token} />
      </div>

      <h2>Sound &amp; playback</h2>
      <div className="panel">
        <p className="muted small" style={{ marginTop: 0, marginBottom: 0 }}>
          Sound is configured locally in the Mac app&apos;s popover — source (built-in ping, local file, folder
          playlist), shuffle/repeat, volume, playback mode, and session goals. The website deliberately can&apos;t
          change what plays on your machine. Music providers (Apple Music later, Spotify further) connect in the
          app and are never a sign-in method.
        </p>
      </div>

      <h2>Agent hooks</h2>
      <div className="panel">
        <p className="muted small" style={{ marginTop: 0, marginBottom: 0 }}>
          Hooks for Claude Code, Codex, Gemini CLI, and Grok are installed and tested from the Mac app (popover →
          Coding tools), or via <code>loopa install-hook</code> / <code>loopa test-hook</code>. Their live status is
          detected on your machine, so it lives there.
        </p>
      </div>

      <h2>Advanced</h2>
      <div className="panel">
        <p className="muted small" style={{ marginTop: 0 }}>
          Local data export: everything the app knows is already yours, in{" "}
          <code>~/Library/Application Support/Loopa/</code> (state.json, events.json). Reset the local session from
          the popover; clear queued sync events by deleting events.json while the app is closed. Account/data
          deletion isn&apos;t self-serve yet — see the <Link href="/privacy">privacy policy</Link>.
        </p>
        <LogoutButton />
      </div>
    </>
  );
}
