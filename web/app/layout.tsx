import type { Metadata } from "next";
import Link from "next/link";
import { currentUser } from "../lib/auth";
import { AccountMenu, NavLinks } from "../components/nav";
import { Logo } from "../components/logo";
import { appearanceDataAttributes, DEFAULT_APPEARANCE, getUserAppearance } from "../lib/appearance";
import "./globals.css";

export const metadata: Metadata = {
  title: "Loopa — reverse Strava for engineers",
  description: "Play music when your coding agent finishes. Track the damage later.",
};

export const dynamic = "force-dynamic";

export default async function RootLayout({ children }: { children: React.ReactNode }) {
  const user = await currentUser();
  const appearance = user ? getUserAppearance(user.id) : DEFAULT_APPEARANCE;
  return (
    <html lang="en" {...appearanceDataAttributes(appearance)}>
      <head>
        <link rel="preconnect" href="https://fonts.googleapis.com" />
        <link rel="preconnect" href="https://fonts.gstatic.com" crossOrigin="anonymous" />
        <link
          href="https://fonts.googleapis.com/css2?family=Space+Grotesk:wght@400;500;600;700&family=Space+Mono:ital,wght@0,400;0,700;1,400&display=swap"
          rel="stylesheet"
        />
      </head>
      <body>
        <div className="appearance-background" aria-hidden="true" />
        <nav>
          <div className="shell">
            <Link href="/" className="brand">
              <Logo size={24} withWordmark />
            </Link>
            <NavLinks signedIn={user != null} />
            <span className="spacer" />
            {user ? (
              <AccountMenu user={{ username: user.username, display_name: user.display_name, avatar_ext: user.avatar_ext }} />
            ) : (
              <Link href="/login" className="nav-link">
                Sign in
              </Link>
            )}
          </div>
        </nav>
        <main className="shell">{children}</main>
        <footer className="site-footer shell">
          <span>
            Loopa · reverse Strava for engineers · <Link href="/privacy">Privacy</Link> ·{" "}
            <Link href="/terms">Terms</Link>
          </span>
        </footer>
      </body>
    </html>
  );
}
