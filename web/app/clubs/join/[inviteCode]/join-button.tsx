"use client";

import { useRouter } from "next/navigation";
import { useState } from "react";

export function JoinClubButton({ inviteCode }: { inviteCode: string }) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  async function join() {
    setBusy(true);
    setError(null);
    try {
      const response = await fetch(`/api/clubs/join/${encodeURIComponent(inviteCode)}`, { method: "POST" });
      const body = await response.json();
      if (!response.ok) throw new Error(body.error ?? "Could not join the club.");
      router.push(`/clubs/${body.club.slug}`);
      router.refresh();
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : "Could not join the club.");
      setBusy(false);
    }
  }
  return <div><button onClick={join} disabled={busy}>{busy ? "Joining…" : "Join Club"}</button>{error && <p className="error" role="alert">{error}</p>}</div>;
}
