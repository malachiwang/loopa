"use client";

import { useRouter } from "next/navigation";
import { useState } from "react";

type View = "signin" | "create" | "token";

export default function LoginPage() {
  const [view, setView] = useState<View>("signin");

  return (
    <div style={{ maxWidth: 380, margin: "2.5rem auto 0" }}>
      <h1 style={{ textAlign: "center" }}>Loopa</h1>
      <p className="tagline" style={{ textAlign: "center" }}>
        reverse Strava for engineers
      </p>

      <div className="panel">
        <p className="muted small" style={{ marginTop: 0, textAlign: "center" }}>
          {view === "create" ? "Create your account" : "Log in to continue"}
        </p>

        {view === "signin" && <SignInForm />}
        {view === "create" && <CreateForm />}
        {view === "token" && <TokenForm />}

        <p className="small" style={{ textAlign: "center", marginBottom: 0 }}>
          {view !== "create" && (
            <a href="#create" onClick={(e) => { e.preventDefault(); setView("create"); }}>
              Create account
            </a>
          )}
          {view === "create" && (
            <a href="#signin" onClick={(e) => { e.preventDefault(); setView("signin"); }}>
              Log in instead
            </a>
          )}
          {" · "}
          {view !== "token" ? (
            <a href="#token" onClick={(e) => { e.preventDefault(); setView("token"); }} className="faint">
              Use access token
            </a>
          ) : (
            <a href="#signin" onClick={(e) => { e.preventDefault(); setView("signin"); }} className="faint">
              Use password
            </a>
          )}
        </p>
        <p className="faint small" style={{ textAlign: "center", margin: "1rem 0 0" }}>
          Google, Apple, and GitHub sign-in are coming later.
        </p>
      </div>
    </div>
  );
}

function useAuthSubmit() {
  const router = useRouter();
  const [error, setError] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function submit(endpoint: string, payload: object) {
    setBusy(true);
    setError(null);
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
      const requested = new URLSearchParams(window.location.search).get("next");
      const next = requested?.startsWith("/") && !requested.startsWith("//") ? requested : "/dashboard";
      router.push(next);
      router.refresh();
    } catch {
      setError("Network error");
      setBusy(false);
    }
  }
  return { submit, error, busy };
}

function PasswordInput({
  id,
  name,
  autoComplete,
  value,
  onChange,
  placeholder,
}: {
  id: string;
  name: string;
  autoComplete: string;
  value: string;
  onChange: (v: string) => void;
  placeholder?: string;
}) {
  const [show, setShow] = useState(false);
  return (
    <div style={{ position: "relative" }}>
      <input
        id={id}
        name={name}
        type={show ? "text" : "password"}
        autoComplete={autoComplete}
        value={value}
        onChange={(e) => onChange(e.target.value)}
        placeholder={placeholder}
        style={{ width: "100%", maxWidth: "100%", paddingRight: "2.4rem" }}
      />
      <button
        type="button"
        onClick={() => setShow(!show)}
        aria-label={show ? "Hide password" : "Show password"}
        style={{
          position: "absolute", right: 6, top: "50%", transform: "translateY(-50%)",
          background: "none", border: "none", color: "var(--muted)", cursor: "pointer",
          padding: "0.2rem", fontSize: "0.8rem",
        }}
      >
        {show ? "hide" : "show"}
      </button>
    </div>
  );
}

function SignInForm() {
  const { submit, error, busy } = useAuthSubmit();
  const [username, setUsername] = useState("");
  const [password, setPassword] = useState("");

  return (
    <form
      method="post"
      onSubmit={(e) => {
        e.preventDefault();
        submit("/api/auth/login", { username, password });
      }}
    >
      <label htmlFor="username">Username or email</label>
      <input
        id="username"
        name="username"
        type="text"
        autoComplete="username"
        value={username}
        onChange={(e) => setUsername(e.target.value)}
        style={{ width: "100%", maxWidth: "100%" }}
        autoFocus
      />
      <label htmlFor="current-password">Password</label>
      <PasswordInput id="current-password" name="password" autoComplete="current-password" value={password} onChange={setPassword} />
      <button type="submit" disabled={busy || username.trim().length < 2 || password.length < 4} style={{ width: "100%", marginTop: "0.9rem" }}>
        {busy ? "One moment…" : "Continue"}
      </button>
      {error && <p className="error">{error}</p>}
    </form>
  );
}

function CreateForm() {
  const { submit, error, busy } = useAuthSubmit();
  const [username, setUsername] = useState("");
  const [email, setEmail] = useState("");
  const [displayName, setDisplayName] = useState("");
  const [password, setPassword] = useState("");
  const [confirm, setConfirm] = useState("");
  const mismatch = confirm.length > 0 && confirm !== password;

  return (
    <form
      method="post"
      onSubmit={(e) => {
        e.preventDefault();
        if (password !== confirm) return;
        submit("/api/auth/register", { username, email, display_name: displayName, password });
      }}
    >
      <label htmlFor="new-username">Username</label>
      <input
        id="new-username"
        name="username"
        type="text"
        autoComplete="username"
        value={username}
        onChange={(e) => setUsername(e.target.value)}
        style={{ width: "100%", maxWidth: "100%" }}
        autoFocus
      />
      <label htmlFor="new-email">Email (optional)</label>
      <input
        id="new-email"
        name="email"
        type="email"
        autoComplete="email"
        value={email}
        onChange={(e) => setEmail(e.target.value)}
        style={{ width: "100%", maxWidth: "100%" }}
      />
      <label htmlFor="display-name">Display name (optional)</label>
      <input
        id="display-name"
        name="name"
        type="text"
        autoComplete="name"
        maxLength={48}
        value={displayName}
        onChange={(e) => setDisplayName(e.target.value)}
        style={{ width: "100%", maxWidth: "100%" }}
      />
      <label htmlFor="new-password">Password</label>
      <PasswordInput id="new-password" name="new-password" autoComplete="new-password" value={password} onChange={setPassword} />
      <label htmlFor="confirm-password">Confirm password</label>
      <PasswordInput id="confirm-password" name="confirm-password" autoComplete="new-password" value={confirm} onChange={setConfirm} />
      {mismatch && <p className="error" style={{ margin: "0.3rem 0 0" }}>Passwords don&apos;t match</p>}
      <button
        type="submit"
        disabled={busy || username.trim().length < 2 || password.length < 4 || password !== confirm}
        style={{ width: "100%", marginTop: "0.9rem" }}
      >
        {busy ? "One moment…" : "Create account"}
      </button>
      {error && <p className="error">{error}</p>}
    </form>
  );
}

function TokenForm() {
  const { submit, error, busy } = useAuthSubmit();
  const [token, setToken] = useState("");

  return (
    <form
      method="post"
      onSubmit={(e) => {
        e.preventDefault();
        submit("/api/auth/login", { token });
      }}
    >
      <label htmlFor="token">Access token</label>
      <input
        id="token"
        name="token"
        type="text"
        autoComplete="off"
        value={token}
        onChange={(e) => setToken(e.target.value)}
        style={{ width: "100%", maxWidth: "100%" }}
        autoFocus
      />
      <p className="faint small" style={{ margin: "0.3rem 0 0" }}>
        The token the Mac app uses (Settings → Connect the Mac app).
      </p>
      <button type="submit" disabled={busy || token.trim().length < 8} style={{ width: "100%", marginTop: "0.9rem" }}>
        {busy ? "One moment…" : "Continue"}
      </button>
      {error && <p className="error">{error}</p>}
    </form>
  );
}
