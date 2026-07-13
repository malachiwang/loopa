"use client";

import { useRouter } from "next/navigation";
import { useState } from "react";

export function CreateClubForm() {
  const router = useRouter();
  const [name, setName] = useState("");
  const [description, setDescription] = useState("");
  const [slug, setSlug] = useState("");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  async function submit(event: React.FormEvent) {
    event.preventDefault();
    setBusy(true);
    setError(null);
    try {
      const response = await fetch("/api/clubs", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ name, description, slug }),
      });
      const body = await response.json();
      if (!response.ok) throw new Error(body.error ?? "Could not create the club.");
      router.push(`/clubs/${body.club.slug}`);
      router.refresh();
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : "Could not create the club.");
      setBusy(false);
    }
  }

  return (
    <form onSubmit={submit} className="club-form">
      <label htmlFor="club-name">Club name</label>
      <input id="club-name" value={name} onChange={(event) => setName(event.target.value)} maxLength={60} required autoFocus />
      <label htmlFor="club-description">Description <span className="faint">(optional)</span></label>
      <textarea id="club-description" value={description} onChange={(event) => setDescription(event.target.value)} maxLength={280} rows={4} />
      <label htmlFor="club-slug">URL slug <span className="faint">(optional)</span></label>
      <input id="club-slug" value={slug} onChange={(event) => setSlug(event.target.value.toLowerCase())} maxLength={48} pattern="[a-z0-9]+(?:-[a-z0-9]+)*" placeholder="generated-from-name" />
      <p className="faint small">Private for now. Only members can see the room, its members, or its rankings.</p>
      <button type="submit" disabled={busy || name.trim().length < 2}>{busy ? "Opening the room…" : "Create private club"}</button>
      {error && <p className="error" role="alert">{error}</p>}
    </form>
  );
}
