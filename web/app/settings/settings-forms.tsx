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
  const [current, setCurrent] = useState("");
  const [password, setPassword] = useState("");
  const [confirm, setConfirm] = useState("");
  const [show, setShow] = useState(false);
  const [message, setMessage] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);
  const mismatch = confirm.length > 0 && confirm !== password;

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    if (password !== confirm) return;
    setBusy(true);
    const res = await fetch("/api/profile", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ password, current_password: current }),
    });
    const body = await res.json().catch(() => ({}));
    setMessage(res.ok ? "Password saved." : (body.error ?? "Failed."));
    setCurrent("");
    setPassword("");
    setConfirm("");
    setBusy(false);
    router.refresh();
  }

  const type = show ? "text" : "password";
  return (
    <form onSubmit={submit}>
      <label>{hasPassword ? "Change password" : "Set a password"}</label>
      {!hasPassword && (
        <p className="faint small" style={{ margin: "0 0 0.4rem" }}>
          This account predates passwords and currently signs in by access token.
        </p>
      )}
      <div style={{ display: "grid", gap: "0.4rem", maxWidth: 280 }}>
        {hasPassword && (
          <input
            name="current-password"
            type={type}
            autoComplete="current-password"
            placeholder="Current password"
            value={current}
            onChange={(e) => setCurrent(e.target.value)}
          />
        )}
        <input
          name="new-password"
          type={type}
          autoComplete="new-password"
          placeholder="New password"
          value={password}
          onChange={(e) => setPassword(e.target.value)}
        />
        <input
          name="confirm-password"
          type={type}
          autoComplete="new-password"
          placeholder="Confirm new password"
          value={confirm}
          onChange={(e) => setConfirm(e.target.value)}
        />
      </div>
      {mismatch && <p className="error" style={{ margin: "0.3rem 0 0" }}>Passwords don&apos;t match</p>}
      <p className="row" style={{ marginBottom: 0, marginTop: "0.6rem" }}>
        <button type="submit" disabled={busy || password.length < 4 || password !== confirm || (hasPassword && current.length === 0)}>
          Save password
        </button>
        <button type="button" className="secondary" onClick={() => setShow(!show)}>
          {show ? "Hide" : "Show"}
        </button>
        {message && <span className="muted small">{message}</span>}
      </p>
    </form>
  );
}

export function AvatarForm({ hasAvatar }: { hasAvatar: boolean }) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<string | null>(null);

  async function upload(file: File) {
    setBusy(true);
    const form = new FormData();
    form.append("file", file);
    const res = await fetch("/api/avatar", { method: "POST", body: form });
    const body = await res.json().catch(() => ({}));
    setMessage(res.ok ? "Avatar updated." : (body.error ?? "Upload failed."));
    setBusy(false);
    router.refresh();
  }

  async function remove() {
    setBusy(true);
    await fetch("/api/avatar", { method: "DELETE" });
    setMessage("Back to the default cover.");
    setBusy(false);
    router.refresh();
  }

  return (
    <div>
      <label htmlFor="avatar-file">Profile picture</label>
      <p className="row" style={{ margin: 0 }}>
        <input
          id="avatar-file"
          type="file"
          accept="image/png,image/jpeg,image/webp"
          disabled={busy}
          onChange={(e) => {
            const file = e.target.files?.[0];
            if (file) upload(file);
            e.target.value = "";
          }}
          style={{ maxWidth: 260 }}
        />
        {hasAvatar && (
          <button type="button" className="secondary" onClick={remove} disabled={busy}>
            Remove
          </button>
        )}
        {message && <span className="muted small">{message}</span>}
      </p>
      <p className="faint small" style={{ margin: "0.3rem 0 0" }}>
        PNG/JPEG/WebP, max 2 MB. No upload? You keep the generated album-cover default.
      </p>
    </div>
  );
}

/// The app token is a secret: hidden by default, copy-as-command, one-click
/// regenerate. `serverUrl` comes from the server (env or request origin) —
/// never hardcoded localhost outside local dev.
export function TokenPanel({ token, serverUrl }: { token: string; serverUrl: string }) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [revealed, setRevealed] = useState(false);
  const [message, setMessage] = useState<string | null>(null);

  const command = `loopa signin --server ${serverUrl} --token ${token}`;
  const maskedCommand = `loopa signin --server ${serverUrl} --token ••••••••••••`;

  async function copyCommand() {
    try {
      await navigator.clipboard.writeText(command);
      setMessage("Command copied — paste it in a terminal.");
    } catch {
      setMessage("Clipboard unavailable — reveal and copy manually.");
    }
  }

  async function regenerate() {
    if (!confirm("Regenerate the token? The Mac app will need to sign in again.")) return;
    setBusy(true);
    const res = await fetch("/api/token", { method: "POST" });
    setMessage(res.ok ? "New token issued. Re-run the connect command in the app." : "Failed.");
    setRevealed(false);
    setBusy(false);
    router.refresh();
  }

  return (
    <>
      <p className="muted small" style={{ marginTop: 0 }}>
        Run this in a terminal, or paste the token into the widget&apos;s Account section:
      </p>
      <pre style={{ userSelect: revealed ? "text" : "none" }}>{revealed ? command : maskedCommand}</pre>
      <p className="row" style={{ marginBottom: 0 }}>
        <button onClick={copyCommand}>Copy command</button>
        <button className="secondary" onClick={() => setRevealed(!revealed)}>
          {revealed ? "Hide token" : "Reveal token"}
        </button>
        <button className="secondary" onClick={regenerate} disabled={busy}>
          Regenerate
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
