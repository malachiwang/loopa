"use client";

import { useRouter } from "next/navigation";
import { useState } from "react";

type Mode = "signin" | "create";

export default function LoginPage() {
  const router = useRouter();
  const [mode, setMode] = useState<Mode>("signin");
  const [username, setUsername] = useState("");
  const [password, setPassword] = useState("");
  const [displayName, setDisplayName] = useState("");
  const [bio, setBio] = useState("");
  const [token, setToken] = useState("");
  const [useToken, setUseToken] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    setError(null);
    const endpoint = mode === "create" ? "/api/auth/register" : "/api/auth/login";
    const payload =
      mode === "create"
        ? { username, password, display_name: displayName, bio }
        : useToken
          ? { token }
          : { username, password };
    try {
      const res = await fetch(endpoint, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(payload),
      });
      const body = await res.json();
      if (!res.ok) {
        setError(body.error ?? "Something went wrong");
        setBusy(false);
        return;
      }
      router.push("/dashboard");
      router.refresh();
    } catch {
      setError("Network error — is the server running?");
      setBusy(false);
    }
  }

  const tab = (m: Mode, label: string) => (
    <button
      type="button"
      className={mode === m ? "" : "secondary"}
      onClick={() => {
        setMode(m);
        setError(null);
      }}
    >
      {label}
    </button>
  );

  return (
    <>
      <h1>Loopa</h1>
      <p className="tagline">reverse Strava for engineers</p>

      <div className="panel" style={{ maxWidth: 440 }}>
        <div className="row" style={{ marginBottom: "0.4rem" }}>
          {tab("signin", "Sign in")}
          {tab("create", "Create account")}
        </div>

        <form onSubmit={submit}>
          {mode === "signin" && !useToken && (
            <>
              <label htmlFor="username">Username</label>
              <input id="username" type="text" value={username} onChange={(e) => setUsername(e.target.value)} autoFocus />
              <label htmlFor="password">Password</label>
              <input
                id="password"
                type="password"
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                style={{ maxWidth: 380, width: "100%" }}
              />
            </>
          )}

          {mode === "signin" && useToken && (
            <>
              <label htmlFor="token">Access token</label>
              <input id="token" type="text" value={token} onChange={(e) => setToken(e.target.value)} autoFocus />
              <p className="faint small">The same token the Mac app uses. Find it in Settings once signed in.</p>
            </>
          )}

          {mode === "create" && (
            <>
              <label htmlFor="new-username">Username</label>
              <input id="new-username" type="text" value={username} onChange={(e) => setUsername(e.target.value)} autoFocus />
              <label htmlFor="new-display">Display name (optional)</label>
              <input id="new-display" type="text" value={displayName} onChange={(e) => setDisplayName(e.target.value)} maxLength={48} />
              <label htmlFor="new-bio">Bio (optional)</label>
              <input id="new-bio" type="text" value={bio} onChange={(e) => setBio(e.target.value)} maxLength={280} />
              <label htmlFor="new-password">Password</label>
              <input
                id="new-password"
                type="password"
                value={password}
                onChange={(e) => setPassword(e.target.value)}
                style={{ maxWidth: 380, width: "100%" }}
              />
            </>
          )}

          <p className="row" style={{ marginBottom: 0, marginTop: "0.9rem" }}>
            <button
              type="submit"
              disabled={busy || (mode === "signin" && useToken ? token.trim().length < 8 : username.trim().length < 2 || password.length < 4)}
            >
              {busy ? "One moment…" : mode === "create" ? "Create account" : "Sign in"}
            </button>
            {mode === "signin" && (
              <button
                type="button"
                className="secondary"
                onClick={() => {
                  setUseToken(!useToken);
                  setError(null);
                }}
              >
                {useToken ? "Use password instead" : "Use access token instead"}
              </button>
            )}
          </p>
          {error && <p className="error">{error}</p>}
        </form>
      </div>

      <p className="faint small" style={{ maxWidth: 460 }}>
        Local dev accounts: stored in this server&apos;s database, no email required. Google/Apple sign-in is planned
        for a hosted deployment. Music providers (Apple Music, Spotify — later) connect in the app and are never a
        way to sign in.
      </p>
    </>
  );
}
