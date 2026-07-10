import Link from "next/link";

export default function TermsPage() {
  return (
    <>
      <h1>Terms</h1>
      <p className="muted small">Lightweight, like the product. Last updated July 2026.</p>

      <div className="panel">
        <ol className="steps" style={{ margin: 0 }}>
          <li>Loopa is provided as-is, no warranty. It plays sounds and counts things.</li>
          <li>The leaderboards are for fun. There is no anti-cheat; padding your ticket count only devalues your own victory noise.</li>
          <li>Don&apos;t use the service to harass people, impersonate people, or store anything sensitive in a bio.</li>
          <li>Accounts that abuse the service can be removed.</li>
          <li>Privacy commitments live in the <Link href="/privacy">privacy policy</Link> and take precedence.</li>
        </ol>
      </div>
    </>
  );
}
