import type { Metadata } from "next";
import Link from "next/link";
import { currentUser } from "../lib/auth";
import "./globals.css";

export const metadata: Metadata = {
  title: "Loopa — reverse Strava for engineers",
  description: "Track AI coding completions. Play your victory sound. Climb goofy leaderboards.",
};

export const dynamic = "force-dynamic";

export default async function RootLayout({ children }: { children: React.ReactNode }) {
  const user = await currentUser();
  return (
    <html lang="en">
      <body>
        <nav>
          <Link href="/" className="brand">
            Loopa
          </Link>
          <Link href="/leaderboard">Leaderboard</Link>
          <Link href="/#download">Download</Link>
          <span className="spacer" />
          {user ? (
            <Link href="/settings">@{user.username}</Link>
          ) : (
            <Link href="/login">Sign in</Link>
          )}
        </nav>
        <main>{children}</main>
      </body>
    </html>
  );
}
