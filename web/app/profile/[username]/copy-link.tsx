"use client";

import { useState } from "react";

export function CopyLinkButton({ username }: { username: string }) {
  const [copied, setCopied] = useState(false);

  async function copy() {
    try {
      await navigator.clipboard.writeText(`${window.location.origin}/profile/${username}`);
      setCopied(true);
      setTimeout(() => setCopied(false), 1800);
    } catch {
      // Clipboard unavailable (permissions/http) — no crash, no drama.
    }
  }

  return (
    <button className="secondary" onClick={copy}>
      {copied ? "Copied ✓" : "Copy profile link"}
    </button>
  );
}
