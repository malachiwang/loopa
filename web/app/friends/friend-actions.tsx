"use client";

import { useRouter } from "next/navigation";
import { useState } from "react";

export function AddFriendForm() {
  const router = useRouter();
  const [username, setUsername] = useState("");
  const [message, setMessage] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function submit(e: React.FormEvent) {
    e.preventDefault();
    setBusy(true);
    const res = await fetch("/api/friends", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ action: "request", username }),
    });
    const body = await res.json();
    setMessage(body.message ?? body.error ?? "Done.");
    setUsername("");
    setBusy(false);
    router.refresh();
  }

  return (
    <form onSubmit={submit} className="row">
      <input
        type="text"
        placeholder="username"
        value={username}
        onChange={(e) => setUsername(e.target.value)}
        style={{ maxWidth: 220 }}
        aria-label="friend username"
      />
      <button type="submit" disabled={busy || username.trim().length < 2}>
        Send request
      </button>
      {message && <span className="muted small">{message}</span>}
    </form>
  );
}

export function RespondButtons({ id }: { id: number }) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);

  async function respond(accept: boolean) {
    setBusy(true);
    await fetch("/api/friends", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ action: "respond", id, accept }),
    });
    router.refresh();
    setBusy(false);
  }

  return (
    <span className="row">
      <button disabled={busy} onClick={() => respond(true)}>
        Accept
      </button>
      <button className="secondary" disabled={busy} onClick={() => respond(false)}>
        Decline
      </button>
    </span>
  );
}
