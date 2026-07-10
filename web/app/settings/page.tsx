import Link from "next/link";
import { redirect } from "next/navigation";
import { currentUser } from "../../lib/auth";
import { LogoutButton } from "./logout-button";

export const dynamic = "force-dynamic";

export default async function SettingsPage() {
  const user = await currentUser();
  if (!user) redirect("/login");

  return (
    <>
      <h1>Settings</h1>
      <p className="muted">
        Signed in as <Link href={`/profile/${user.username}`}>@{user.username}</Link>
      </p>

      <div className="panel">
        <strong>Connect the Mac app</strong>
        <p className="muted small">
          This token lets Loopa sync your completion stats. Paste it into the popover&apos;s Account section, or
          run:
        </p>
        <pre>{`loopa signin --server http://localhost:3000 --token ${user.token}`}</pre>
        <p className="muted small">
          Treat it like a password for your goofy leaderboard career. Syncing sends event metadata and two
          lifetime counters — never code, prompts, or file paths.
        </p>
      </div>

      <div className="panel">
        <strong>Sign out of the website</strong>
        <p className="muted small">The Mac app stays signed in until you sign out there too.</p>
        <LogoutButton />
      </div>
    </>
  );
}
