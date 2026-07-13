"use client";

import { useRouter } from "next/navigation";
import { useState } from "react";

async function clubAction(slug: string, payload: object) {
  const response = await fetch(`/api/clubs/${encodeURIComponent(slug)}`, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(payload),
  });
  const body = await response.json();
  if (!response.ok) throw new Error(body.error ?? "Club action failed.");
  return body;
}

export function InviteControls({ slug, activeInvites, multipleInvites }: { slug: string; activeInvites: Array<{ id: number; use_count: number }>; multipleInvites: boolean }) {
  const router = useRouter();
  const [inviteURL, setInviteURL] = useState<string | null>(null);
  const [message, setMessage] = useState<string | null>(null);
  const [busy, setBusy] = useState(false);

  async function generate(regenerate: boolean) {
    setBusy(true);
    setMessage(null);
    try {
      const body = await clubAction(slug, { action: regenerate ? "regenerate-invite" : "create-invite" });
      const url = `${window.location.origin}/clubs/join/${body.inviteCode}`;
      setInviteURL(url);
      try {
        await navigator.clipboard.writeText(url);
        setMessage("Invite copied. Its raw code is shown only this time.");
      } catch {
        setMessage("Invite created. Copy it below; its raw code is shown only this time.");
      }
      router.refresh();
    } catch (caught) {
      setMessage(caught instanceof Error ? caught.message : "Could not create an invite.");
    } finally {
      setBusy(false);
    }
  }

  async function copy() {
    if (!inviteURL) return;
    try {
      await navigator.clipboard.writeText(inviteURL);
      setMessage("Invite copied.");
    } catch {
      setMessage("Clipboard access was blocked. Select and copy the link below.");
    }
  }

  async function revoke(id: number) {
    setBusy(true);
    setMessage(null);
    try {
      await clubAction(slug, { action: "revoke-invite", inviteId: id });
      setInviteURL(null);
      router.refresh();
    } catch (caught) {
      setMessage(caught instanceof Error ? caught.message : "Could not revoke the invite.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="club-control-stack">
      <div className="row">
        <button disabled={busy} onClick={() => generate(!multipleInvites && activeInvites.length > 0)}>
          {activeInvites.length === 0 ? "Create invite link" : multipleInvites ? "Create another invite" : "Regenerate invite"}
        </button>
        {multipleInvites && activeInvites.length > 0 && <button className="secondary" disabled={busy} onClick={() => generate(true)}>Regenerate all invites</button>}
        {inviteURL && <button className="secondary" disabled={busy} onClick={copy}>Copy invite link</button>}
      </div>
      {inviteURL && <input className="club-invite-url" value={inviteURL} readOnly onFocus={(event) => event.currentTarget.select()} aria-label="New club invite link" />}
      {activeInvites.map((invite) => (
        <div className="club-active-invite" key={invite.id}>
          <span className="muted small">Active invite · {invite.use_count} use{invite.use_count === 1 ? "" : "s"}</span>
          <button className="danger-link" disabled={busy} onClick={() => revoke(invite.id)}>Revoke</button>
        </div>
      ))}
      <p className="faint small">For security, Loopa stores only a hash of invite codes. Existing links cannot be revealed again; regenerate one when needed.</p>
      {message && <p className="small" role="status">{message}</p>}
    </div>
  );
}

export function RemoveMemberButton({ slug, memberId, username }: { slug: string; memberId: number; username: string }) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<string | null>(null);
  async function remove() {
    if (!window.confirm(`Remove @${username} from this club?`)) return;
    setBusy(true);
    try {
      await clubAction(slug, { action: "remove-member", memberId });
      router.refresh();
    } catch (caught) {
      setMessage(caught instanceof Error ? caught.message : "Could not remove this member.");
      setBusy(false);
    }
  }
  return <span>{message ? <span className="error small">{message}</span> : <button className="danger-link" disabled={busy} onClick={remove}>{busy ? "Removing…" : "Remove"}</button>}</span>;
}

export function RoleButton({ slug, memberId, role }: { slug: string; memberId: number; role: "admin" | "member" }) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const nextRole = role === "admin" ? "member" : "admin";
  async function changeRole() {
    setBusy(true);
    setError(null);
    try {
      await clubAction(slug, { action: "set-role", memberId, role: nextRole });
      router.refresh();
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : "Could not change this role.");
      setBusy(false);
    }
  }
  return error
    ? <span className="error small">{error}</span>
    : <button className="secondary role-button" disabled={busy} onClick={changeRole}>{busy ? "Updating…" : role === "admin" ? "Demote" : "Make admin"}</button>;
}

export function LeaveClubButton({ slug }: { slug: string }) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  async function leave() {
    if (!window.confirm("Leave this club? You will need another invite to return.")) return;
    setBusy(true);
    try {
      await clubAction(slug, { action: "leave" });
      router.push("/clubs");
      router.refresh();
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : "Could not leave the club.");
      setBusy(false);
    }
  }
  return <div><button className="secondary" disabled={busy} onClick={leave}>{busy ? "Leaving…" : "Leave club"}</button>{error && <p className="error small">{error}</p>}</div>;
}
