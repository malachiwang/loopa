"use client";

import Link from "next/link";
import { useRouter } from "next/navigation";
import { useEffect, useState } from "react";
import type { UpgradePrompt as UpgradePromptData } from "../lib/upgrade-prompts";

export function UpgradePrompt({ prompt }: { prompt: UpgradePromptData }) {
  const router = useRouter();
  const [hidden, setHidden] = useState(false);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    fetch("/api/upgrade-prompts", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ action: "seen", promptId: prompt.id }),
    }).catch(() => undefined);
  }, [prompt.id]);

  async function startTrial() {
    setBusy(true);
    setError(null);
    const endpoint = prompt.target === "club_plus" && prompt.clubSlug
      ? `/api/entitlements/clubs/${encodeURIComponent(prompt.clubSlug)}/trial`
      : "/api/entitlements/user/trial";
    try {
      const response = await fetch(endpoint, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ promptId: prompt.id }),
      });
      const body = await response.json();
      if (!response.ok) throw new Error(body.error ?? "Could not start the trial.");
      router.refresh();
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : "Could not start the trial.");
      setBusy(false);
    }
  }

  async function dismiss() {
    setHidden(true);
    await fetch("/api/upgrade-prompts", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ action: "dismiss", promptId: prompt.id }),
    }).catch(() => undefined);
  }

  if (hidden) return null;
  return (
    <aside className="upgrade-prompt" aria-label="Optional plan trial">
      <span className="upgrade-prompt-label">Optional upgrade</span>
      <div className="upgrade-prompt-copy"><strong>{prompt.title}</strong><p>{prompt.body}</p></div>
      <div className="upgrade-prompt-actions">
        {prompt.ctaLabel.startsWith("See") ? <Link className="cta" href="/settings#plan">{prompt.ctaLabel}</Link> : <button disabled={busy} onClick={startTrial}>{busy ? "Starting…" : prompt.ctaLabel}</button>}
        {prompt.dismissible && <button className="secondary" disabled={busy} onClick={dismiss}>Not now</button>}
      </div>
      {error && <p className="error" role="alert">{error}</p>}
    </aside>
  );
}
