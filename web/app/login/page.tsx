"use client";

import { useRouter } from "next/navigation";
import { useState } from "react";

export default function LoginPage() {
  const router = useRouter();
  const [username, setUsername] = useState("");
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const res = await fetch("/api/auth/login", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ username }),
      });
      const body = await res.json();
      if (!res.ok) {
        setError(body.error ?? "Sign-in failed");
        setBusy(false);
        return;
      }
      router.push("/settings");
      router.refresh();
    } catch {
      setError("Network error");
      setBusy(false);
    }
  }

  return (
    <>
      <h1>Sign in</h1>
      <p className="muted">
        Dev-mode auth: pick a username and it&apos;s yours. New username, new account. No passwords, no email —
        this is a local leaderboard toy.
      </p>
      <form onSubmit={submit} className="panel">
        <p>
          <input
            type="text"
            placeholder="username"
            value={username}
            onChange={(e) => setUsername(e.target.value)}
            autoFocus
            aria-label="username"
          />
        </p>
        <button type="submit" disabled={busy || username.trim().length < 2}>
          {busy ? "Signing in…" : "Sign in / create account"}
        </button>
        {error && <p className="error">{error}</p>}
      </form>
      <p className="muted small">
        After signing in, grab your app token on the settings page to connect the Mac app.
      </p>
    </>
  );
}
