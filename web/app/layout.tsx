import type { Metadata } from "next";
import Link from "next/link";
import { currentUser } from "../lib/auth";
import "./globals.css";

export const metadata: Metadata = {
  title: "Loopa — reverse Strava for engineers",
  description: "Track coding-agent completions. Play your victory sound. Compare stats with friends.",
};

export const dynamic = "force-dynamic";

export default async function RootLayout({ children }: { children: React.ReactNode }) {
  const user = await currentUser();
  return (
    <html lang="en">
      <body>
        <nav>
          <div className="shell">
            <Link href="/" className="brand">
              Loopa<span>.</span>
            </Link>
            {user && <Link href="/dashboard">Dashboard</Link>}
            <Link href="/leaderboard">Leaderboard</Link>
            {user && <Link href="/activity">Activity</Link>}
            {user && <Link href="/friends">Friends</Link>}
            <Link href="/download">Download</Link>
            <span className="spacer" />
            {user ? (
              <Link href="/settings">@{user.username}</Link>
            ) : (
              <Link href="/login">Sign in</Link>
            )}
          </div>
        </nav>
        <main className="shell">{children}</main>
        <footer className="shell" style={{ borderTop: "1px solid var(--border)", padding: "1rem 1.25rem 2rem" }}>
          <span className="faint small">
            Loopa · reverse Strava for engineers · <Link href="/privacy">Privacy</Link> ·{" "}
            <Link href="/terms">Terms</Link>
          </span>
        </footer>
      </body>
    </html>
  );
}
