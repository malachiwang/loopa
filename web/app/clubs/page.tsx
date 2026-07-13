import Link from "next/link";
import { redirect } from "next/navigation";
import { currentUser } from "../../lib/auth";
import { clubsForUser } from "../../lib/clubs";
import { Panel, Pill } from "../../components/ui";

export const dynamic = "force-dynamic";

export default async function ClubsPage() {
  const user = await currentUser();
  if (!user) redirect("/login?next=/clubs");
  const clubs = clubsForUser(user.id);
  return (
    <>
      <div className="club-heading">
        <div><h1>Clubs</h1><p className="muted small">Private leaderboard rooms. No manager dashboards invited.</p></div>
        <Link className="cta" href="/clubs/new">Create club</Link>
      </div>
      {clubs.length === 0 ? (
        <Panel className="club-empty">
          <h2>No clubs yet</h2>
          <p className="muted">Start a private leaderboard room for the damage.</p>
          <Link className="cta" href="/clubs/new">Create your first club</Link>
        </Panel>
      ) : (
        <div className="club-list">
          {clubs.map((club) => (
            <Link href={`/clubs/${club.slug}`} className="club-list-card" key={club.id}>
              <span className="club-mark" aria-hidden="true">{club.name.slice(0, 2).toUpperCase()}</span>
              <span className="club-list-copy">
                <strong>{club.name}</strong>
                <small>{club.description || "Private club. Stats visible to members only."}</small>
              </span>
              <span className="club-list-meta"><Pill tone={club.role === "owner" ? "accent" : "idle"}>{club.role}</Pill><small>{club.member_count} member{club.member_count === 1 ? "" : "s"}</small></span>
            </Link>
          ))}
        </div>
      )}
    </>
  );
}
