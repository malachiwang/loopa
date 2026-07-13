"use client";

import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { useEffect, useRef, useState } from "react";
import { Avatar, type AvatarUser } from "./avatar";

/// Main nav with real active states: current page lights up (white text +
/// green underline), everything else stays muted.
export function NavLinks({ signedIn }: { signedIn: boolean }) {
  const pathname = usePathname();
  const links: { href: string; label: string }[] = [
    ...(signedIn ? [{ href: "/dashboard", label: "Dashboard" }] : []),
    { href: "/leaderboard", label: "Leaderboard" },
    ...(signedIn
      ? [
          { href: "/activity", label: "Activity" },
          { href: "/friends", label: "Friends" },
          { href: "/clubs", label: "Clubs" },
        ]
      : []),
  ];

  return (
    <>
      {links.map(({ href, label }) => {
        const active = pathname === href || pathname.startsWith(href + "/");
        return (
          <Link key={href} href={href} className={active ? "nav-link active" : "nav-link"} aria-current={active ? "page" : undefined}>
            {label}
          </Link>
        );
      })}
    </>
  );
}

/// Compact account dropdown from the navbar avatar — profile, dashboard,
/// settings, sign out. Nobody should read documentation to sign out.
export function AccountMenu({ user }: { user: AvatarUser }) {
  const router = useRouter();
  const [open, setOpen] = useState(false);
  const ref = useRef<HTMLDivElement>(null);

  useEffect(() => {
    if (!open) return;
    function onClick(e: MouseEvent) {
      if (ref.current && !ref.current.contains(e.target as Node)) setOpen(false);
    }
    function onKey(e: KeyboardEvent) {
      if (e.key === "Escape") setOpen(false);
    }
    document.addEventListener("mousedown", onClick);
    document.addEventListener("keydown", onKey);
    return () => {
      document.removeEventListener("mousedown", onClick);
      document.removeEventListener("keydown", onKey);
    };
  }, [open]);

  async function signOut() {
    await fetch("/api/auth/logout", { method: "POST" });
    setOpen(false);
    router.push("/");
    router.refresh();
  }

  return (
    <div className="account-menu" ref={ref}>
      <button className="account-trigger" onClick={() => setOpen(!open)} aria-expanded={open} aria-haspopup="menu">
        <Avatar user={user} size={26} />
        <span>@{user.username}</span>
      </button>
      {open && (
        <div className="account-dropdown" role="menu">
          <Link href={`/profile/${user.username}`} onClick={() => setOpen(false)}>
            View profile
          </Link>
          <Link href="/dashboard" onClick={() => setOpen(false)}>
            Dashboard
          </Link>
          <Link href="/settings" onClick={() => setOpen(false)}>
            Settings
          </Link>
          <Link href="/clubs" onClick={() => setOpen(false)}>
            Clubs
          </Link>
          <Link href="/settings#connect" onClick={() => setOpen(false)}>
            Connect Mac app
          </Link>
          <Link href="/privacy" onClick={() => setOpen(false)}>
            Privacy
          </Link>
          <button onClick={signOut}>Sign out</button>
        </div>
      )}
    </div>
  );
}
