"use client";

import { useRouter } from "next/navigation";
import { useState } from "react";

export function ProfileForm({
  initialDisplayName,
  initialBio,
  initialVisibility,
}: {
  initialDisplayName: string;
  initialBio: string;
  initialVisibility: string;
}) {
  const router = useRouter();
  const [displayName, setDisplayName] = useState(initialDisplayName);
  const [bio, setBio] = useState(initialBio);
  const [visibility, setVisibility] = useState(initialVisibility);
  const [message, setMessage] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    const res = await fetch("/api/profile", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ display_name: displayName, bio, visibility }),
    });
    setMessage(res.ok ? "Saved." : "Save failed.");
    setBusy(false);
    router.refresh();
  }

  return (
    <form onSubmit={submit}>
      <label htmlFor="display_name">Display name</label>
      <input id="display_name" type="text" value={displayName} onChange={(e) => setDisplayName(e.target.value)} maxLength={48} />

      <label htmlFor="bio">Bio</label>
      <textarea
        id="bio"
        value={bio}
        onChange={(e) => setBio(e.target.value)}
        maxLength={280}
        placeholder="280 characters about your relationship with looping audio."
      />

      <label htmlFor="visibility">Profile visibility</label>
      <select id="visibility" value={visibility} onChange={(e) => setVisibility(e.target.value)} style={{ maxWidth: 220 }}>
        <option value="public">Public — anyone can see stats</option>
        <option value="friends">Friends only</option>
        <option value="private">Private — just you</option>
      </select>

      <p className="row" style={{ marginTop: "0.9rem", marginBottom: 0 }}>
        <button type="submit" disabled={busy}>
          Save profile
        </button>
        {message && <span className="ok">{message}</span>}
      </p>
    </form>
  );
}

const FLAG_LABELS: { key: string; label: string; hint: string }[] = [
  { key: "show_ratings", label: "Show engineer rating & archetype publicly", hint: "The fake-serious grades and your archetype." },
  { key: "show_badges", label: "Show badges publicly", hint: "Badge list on profile, unlocks in the activity feed." },
  { key: "show_breakdown", label: "Show tool breakdown publicly", hint: "Top tool and per-tool boards." },
  { key: "show_usage", label: "Show usage/cost estimates publicly", hint: "Off by default. Currently mostly 'unavailable' anyway." },
  { key: "on_leaderboards", label: "Appear on leaderboards", hint: "All public boards. Off means invisible everywhere ranked." },
  { key: "on_chaos_boards", label: "Appear on chaos boards", hint: "Loops, noise, idle, weekly chaos — the fun-shame section." },
];

export function PersonalityForm({ initial }: { initial: Record<string, boolean> }) {
  const router = useRouter();
  const [flags, setFlags] = useState(initial);
  const [message, setMessage] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    const res = await fetch("/api/profile", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(flags),
    });
    setMessage(res.ok ? "Saved." : "Save failed.");
    setBusy(false);
    router.refresh();
  }

  return (
    <form onSubmit={submit}>
      {FLAG_LABELS.map(({ key, label, hint }) => (
        <p key={key} style={{ margin: "0.45rem 0" }}>
          <label style={{ display: "flex", gap: "0.5rem", alignItems: "baseline", textTransform: "none", letterSpacing: 0, fontSize: "0.88rem", color: "var(--text)" }}>
            <input
              type="checkbox"
              checked={flags[key] ?? false}
              onChange={(e) => setFlags({ ...flags, [key]: e.target.checked })}
              style={{ width: "auto" }}
            />
            <span>
              {label}
              <br />
              <span className="faint small">{hint}</span>
            </span>
          </label>
        </p>
      ))}
      <p className="row" style={{ marginTop: "0.9rem", marginBottom: 0 }}>
        <button type="submit" disabled={busy}>
          Save visibility
        </button>
        {message && <span className="ok">{message}</span>}
      </p>
    </form>
  );
}

export function PasswordForm({ hasPassword }: { hasPassword: boolean }) {
  const router = useRouter();
  const [password, setPassword] = useState("");
  const [message, setMessage] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    const res = await fetch("/api/profile", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ password }),
    });
    const body = await res.json().catch(() => ({}));
    setMessage(res.ok ? "Password set." : (body.error ?? "Failed."));
    setPassword("");
    setBusy(false);
    router.refresh();
  }

  return (
    <form onSubmit={submit}>
      <label htmlFor="password">{hasPassword ? "Change password" : "Set a password"}</label>
      {!hasPassword && (
        <p className="faint small" style={{ margin: "0 0 0.4rem" }}>
          This account predates passwords and currently signs in by access token. Set one to use the normal sign-in.
        </p>
      )}
      <p className="row" style={{ margin: 0 }}>
        <input
          id="password"
          type="password"
          value={password}
          onChange={(e) => setPassword(e.target.value)}
          style={{ maxWidth: 240 }}
        />
        <button type="submit" disabled={busy || password.length < 4}>
          Save
        </button>
        {message && <span className="muted small">{message}</span>}
      </p>
    </form>
  );
}

export function TokenPanel({ token }: { token: string }) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<string | null>(null);

  async function regenerate() {
    if (!confirm("Regenerate the token? The Mac app will need to sign in again.")) return;
    setBusy(true);
    const res = await fetch("/api/token", { method: "POST" });
    setMessage(res.ok ? "New token issued. Re-run signin in the app." : "Failed.");
    setBusy(false);
    router.refresh();
  }

  return (
    <>
      <p className="muted small" style={{ marginTop: 0 }}>
        Paste this into the popover&apos;s Account section, or run:
      </p>
      <pre>{`loopa signin --server http://localhost:3000 --token ${token}`}</pre>
      <p className="row" style={{ marginBottom: 0 }}>
        <button className="secondary" onClick={regenerate} disabled={busy}>
          Regenerate token
        </button>
        {message && <span className="muted small">{message}</span>}
      </p>
    </>
  );
}

export function LogoutButton() {
  const router = useRouter();
  async function logout() {
    await fetch("/api/auth/logout", { method: "POST" });
    router.push("/");
    router.refresh();
  }
  return (
    <button className="danger" onClick={logout}>
      Sign out of the website
    </button>
  );
}
