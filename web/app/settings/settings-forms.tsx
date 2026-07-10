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
