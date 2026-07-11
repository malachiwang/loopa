import Link from "next/link";
import { activityFor, friendsOf, publicUsers } from "../../lib/db";
import { currentUser } from "../../lib/auth";

export const dynamic = "force-dynamic";

const PAGE_SIZE = 30;

export default async function ActivityPage({ searchParams }: { searchParams: Promise<{ page?: string }> }) {
  const { page: rawPage } = await searchParams;
  const page = Math.max(1, Number(rawPage) || 1);
  const viewer = await currentUser();
  // Signed in: you + friends + public users. Signed out: public users only.
  const users = viewer
    ? dedupe([viewer, ...friendsOf(viewer.id), ...publicUsers()])
    : publicUsers();
  // Fetch one extra item to know whether a next page exists; the underlying
  // event window is already bounded (10 days per user).
  const items = activityFor(users, 10, page * PAGE_SIZE + 1);
  const feed = items.slice((page - 1) * PAGE_SIZE, page * PAGE_SIZE);
  const hasNext = items.length > page * PAGE_SIZE;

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
      {(page > 1 || hasNext) && (
        <div className="pager">
          {page > 1 && <Link href={`/activity?page=${page - 1}`}>← Newer</Link>}
          <span>Page {page}</span>
          {hasNext && <Link href={`/activity?page=${page + 1}`}>Older →</Link>}
        </div>
      )}
    </>
  );
}

function dedupe<T extends { id: number }>(users: T[]): T[] {
  const seen = new Set<number>();
  return users.filter((u) => (seen.has(u.id) ? false : (seen.add(u.id), true)));
}
