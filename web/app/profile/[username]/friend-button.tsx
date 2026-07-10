"use client";

import { useRouter } from "next/navigation";
import { useState } from "react";

export function FriendButton({
  username,
  status,
  requestedByMe,
}: {
  username: string;
  status: string | null;
  requestedByMe: boolean;
}) {
  const router = useRouter();
  const [busy, setBusy] = useState(false);

  async function act(body: object) {
    setBusy(true);
    await fetch("/api/friends", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(body),
    });
    router.refresh();
    setBusy(false);
  }

  if (status === "accepted") {
    return (
      <button className="secondary" disabled={busy} onClick={() => act({ action: "remove", username })}>
        Friends ✓ (remove)
      </button>
    );
  }
  if (status === "pending") {
    return (
      <button className="secondary" disabled>
        {requestedByMe ? "Request sent" : "Respond on Friends page"}
      </button>
    );
  }
  return (
    <button disabled={busy} onClick={() => act({ action: "request", username })}>
      Add friend
    </button>
  );
}
