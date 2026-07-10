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
      router.push("/dashboard");
      router.refresh();
    } catch {
      setError("Network error");
      setBusy(false);
    }
  }

  return (
    <>
      <h1>Sign in</h1>
      <p className="muted small" style={{ maxWidth: 520 }}>
        Dev-mode auth: pick a username and it&apos;s yours. New username, new account. No passwords or email yet —
        Google/Apple sign-in is the plan for a real deployment.
      </p>

      <form onSubmit={submit} className="panel" style={{ maxWidth: 420 }}>
        <label htmlFor="username">Username</label>
        <input
          id="username"
          type="text"
          placeholder="username"
          value={username}
          onChange={(e) => setUsername(e.target.value)}
          autoFocus
        />
        <p className="row" style={{ marginBottom: 0 }}>
          <button type="submit" disabled={busy || username.trim().length < 2}>
            {busy ? "Signing in…" : "Sign in / create account"}
          </button>
        </p>
        {error && <p className="error">{error}</p>}
      </form>

      <p className="faint small" style={{ maxWidth: 520 }}>
        Note: connecting Apple Music or Spotify (when those exist) will be a music-source connection in the app,
        not a way to sign in. Account identity and music providers stay separate.
      </p>
    </>
  );
}
