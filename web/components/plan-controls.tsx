"use client";

import { useRouter } from "next/navigation";
import { useState } from "react";
import type { ClubEntitlements, UserEntitlements } from "../lib/entitlements";

function planLabel(plan: UserEntitlements["current_plan"] | ClubEntitlements["current_plan"]): string {
  if (plan === "plus_trial") return "Plus trial";
  if (plan === "plus") return "Plus";
  if (plan === "club_plus_trial") return "Club Plus trial";
  if (plan === "club_plus") return "Club Plus";
  return "Free";
}

export function UserPlanPanel({ entitlements }: { entitlements: UserEntitlements }) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<string | null>(null);

  async function start() {
    setBusy(true);
    setMessage(null);
    const response = await fetch("/api/entitlements/user/trial", { method: "POST", headers: { "Content-Type": "application/json" }, body: "{}" });
    const body = await response.json();
    setMessage(response.ok ? "Plus trial started. The damage has context now." : body.error ?? "Could not start the trial.");
    setBusy(false);
    if (response.ok) router.refresh();
  }

  return (
    <div className="plan-panel-content">
      <PlanStatus label={planLabel(entitlements.current_plan)} active={entitlements.plus_active} days={entitlements.trial_days_remaining} />
      <p className="muted">Plus turns your agent damage into history, recaps, and profile chaos.</p>
      <ul className="plan-benefits"><li>Full weekly damage reports</li><li>Advanced For You and near-you boards</li><li>Longer history and richer identity as those surfaces arrive</li><li>More than one owned club</li></ul>
      {entitlements.trial_available && <div><button disabled={busy} onClick={start}>{busy ? "Starting…" : "Start 14-day Plus trial"}</button><span className="faint small plan-no-card">No card needed.</span></div>}
      {entitlements.trial_ended && <p className="muted small">Trial ended. Paid plans are coming later; there is no checkout yet.</p>}
      {entitlements.current_plan === "plus" && <p className="muted small">Plus active. Billing management will appear here when real billing exists.</p>}
      {message && <p className={message.includes("started") ? "ok" : "error"} role="status">{message}</p>}
    </div>
  );
}

export function ClubPlanPanel({ slug, entitlements, manager, contextualPromptShown }: { slug: string; entitlements: ClubEntitlements; manager: boolean; contextualPromptShown: boolean }) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<string | null>(null);
  async function start() {
    setBusy(true);
    setMessage(null);
    const response = await fetch(`/api/entitlements/clubs/${encodeURIComponent(slug)}/trial`, { method: "POST", headers: { "Content-Type": "application/json" }, body: "{}" });
    const body = await response.json();
    setMessage(response.ok ? "Club Plus trial started." : body.error ?? "Could not start the trial.");
    setBusy(false);
    if (response.ok) router.refresh();
  }
  return (
    <section className="club-plan-panel">
      <div className="club-plan-heading"><div><span className="upgrade-prompt-label">Club plan</span><strong>{planLabel(entitlements.current_plan)}</strong></div><PlanStatus label={planLabel(entitlements.current_plan)} active={entitlements.club_plus_active} days={entitlements.trial_days_remaining} compact /></div>
      <p className="muted small">Club Plus unlocks deeper private rankings, bigger clubs, multiple invite links, group recaps, and custom club identity as they arrive.</p>
      {manager && entitlements.trial_available && !contextualPromptShown && <div><button disabled={busy} onClick={start}>{busy ? "Starting…" : "Start 14-day Club Plus trial"}</button><span className="faint small plan-no-card">No card needed.</span></div>}
      {manager && entitlements.trial_ended && <p className="muted small">This club has used its trial. Paid Club Plus is coming later; no checkout exists yet.</p>}
      {!manager && <p className="faint small">Owners and admins manage the club plan.</p>}
      {message && <p className={message.includes("started") ? "ok" : "error"} role="status">{message}</p>}
    </section>
  );
}

function PlanStatus({ label, active, days, compact = false }: { label: string; active: boolean; days: number; compact?: boolean }) {
  return <div className={`plan-status${active ? " active" : ""}${compact ? " compact" : ""}`}><span>{label}</span>{days > 0 && <small>Trial ends in {days} day{days === 1 ? "" : "s"}</small>}</div>;
}
