import Link from "next/link";
import { activityFor, friendsOf, publicUsers } from "../../lib/db";
import { currentUser } from "../../lib/auth";

export const dynamic = "force-dynamic";

export default async function ActivityPage() {
  const viewer = await currentUser();
  // Signed in: you + friends + public users. Signed out: public users only.
  const users = viewer
    ? dedupe([viewer, ...friendsOf(viewer.id), ...publicUsers()])
    : publicUsers();
  const feed = activityFor(users, 10, 50);

  return (
    <>
      <h1>Activity</h1>
      <p className="muted small">
        Summarized and privacy-safe: counts, streaks, and idle time. What was actually built stays on your machine.
      </p>
      {feed.length === 0 ? (
        <div className="panel">
          <p className="muted small" style={{ margin: 0 }}>
            Quiet in here. Somebody close a ticket.
          </p>
        </div>
      ) : (
        <ul className="feed">
          {feed.map((item, i) => (
            <li key={i}>
              <Link href={`/profile/${item.username}`}>@{item.username}</Link> {item.text}
              <span className="day">{item.day}</span>
            </li>
          ))}
        </ul>
      )}
    </>
  );
}

function dedupe<T extends { id: number }>(users: T[]): T[] {
  const seen = new Set<number>();
  return users.filter((u) => (seen.has(u.id) ? false : (seen.add(u.id), true)));
}
