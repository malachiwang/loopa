import Link from "next/link";
import { headers } from "next/headers";
import { redirect } from "next/navigation";
import { currentUser } from "../../lib/auth";
import { Avatar } from "../../components/avatar";
import { UserPlanPanel } from "../../components/plan-controls";
import { getUserEntitlements } from "../../lib/entitlements";
import { AvatarForm, LogoutButton, PasswordForm, PersonalityForm, ProfileForm, TokenPanel } from "./settings-forms";
import { getUserAppearance } from "../../lib/appearance";
import { AppearanceSettingsForm } from "./appearance-settings";

export const dynamic = "force-dynamic";

/// The app-connect command must point at THIS deployment: env override first,
/// then the request origin. localhost only ever appears because you're on it.
async function serverUrl(): Promise<string> {
  if (process.env.NEXT_PUBLIC_APP_URL) return process.env.NEXT_PUBLIC_APP_URL.replace(/\/$/, "");
  const h = await headers();
  const proto = h.get("x-forwarded-proto") ?? "http";
  const host = h.get("host") ?? "localhost:3000";
  return `${proto}://${host}`;
}

export default async function SettingsPage() {
  const user = await currentUser();
  if (!user) redirect("/login");
  const origin = await serverUrl();
  const entitlements = getUserEntitlements(user.id);
  const appearance = getUserAppearance(user.id);

  return (
    <>
      <h1>Settings</h1>
      <p className="muted small">
        Signed in as <Link href={`/profile/${user.username}`}>@{user.username}</Link>
      </p>

      <h2>Profile</h2>
      <div className="panel">
        <div className="row" style={{ alignItems: "flex-start" }}>
          <Avatar user={user} size={64} />
          <div style={{ flex: 1 }}>
            <AvatarForm hasAvatar={user.avatar_ext != null} />
          </div>
        </div>
        <hr />
        <ProfileForm
          initialDisplayName={user.display_name ?? ""}
          initialBio={user.bio ?? ""}
          initialVisibility={user.visibility}
        />
      </div>

      <h2 id="appearance">Appearance</h2>
      <div className="panel appearance-panel">
        <div className="appearance-intro">
          <strong>Loopa, in different lighting.</strong>
          <p className="muted small">Choose a preset, then tune mode, accent, motion, and background. Changes preview across this page before you save.</p>
        </div>
        <AppearanceSettingsForm initial={appearance} />
      </div>

      <h2 id="plan">Plan</h2>
      <div className="panel plan-panel">
        <UserPlanPanel entitlements={entitlements} />
      </div>

      <h2>Account</h2>
      <div className="panel">
        <PasswordForm hasPassword={user.password_hash != null} />
      </div>

      <h2>Privacy</h2>
      <div className="panel">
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
        <p className="faint small" style={{ marginBottom: 0 }}>
          Profile visibility (in Profile above) is the outer gate. Ratings are for jokes, not performance reviews —{" "}
          <Link href="/privacy">full privacy policy</Link>.
        </p>
      </div>

      <h2 id="connect">Connected app</h2>
      <div className="panel">
        <TokenPanel token={user.token} serverUrl={origin} />
      </div>

      <h2>Developer / Advanced</h2>
      <div className="panel">
        <details>
          <summary className="muted small" style={{ cursor: "pointer" }}>
            Where things live and how to reset them
          </summary>
          <div className="muted small" style={{ marginTop: "0.6rem" }}>
            <p style={{ marginTop: 0 }}>
              Playback, sounds, and agent hooks are controlled in the Mac widget (open Loopa from the menu bar) —
              the website deliberately can&apos;t change what plays on your machine. Music providers (Apple Music,
              Spotify — later) connect in the app and are never a sign-in method.
            </p>
            <p>
              Local data lives in <code>~/Library/Application Support/Loopa/</code> (state.json, events.json).
              Reset the session from the widget footer; clear queued sync events by deleting events.json while the
              app is closed. Account deletion isn&apos;t self-serve yet — see the privacy policy.
            </p>
          </div>
        </details>
        <hr />
        <LogoutButton />
      </div>
    </>
  );
}
