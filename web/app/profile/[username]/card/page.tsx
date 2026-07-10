import { notFound } from "next/navigation";
import { badgesOf, canView, profileStats, userByUsername } from "../../../../lib/db";
import { currentUser } from "../../../../lib/auth";
import { ProfileCard } from "../../../../components/profile-card";

export const dynamic = "force-dynamic";

/// Standalone card view — the thing you screenshot into the group chat.
/// Same visibility rules as the profile: private stays private.
export default async function CardPage({ params }: { params: Promise<{ username: string }> }) {
  const { username } = await params;
  const user = userByUsername(username);
  if (!user) notFound();

  const viewer = await currentUser();
  if (!canView(user, viewer)) {
    return (
      <div className="panel" style={{ maxWidth: 460 }}>
        <p className="muted small" style={{ margin: 0 }}>
          This card belongs to a {user.visibility === "friends" ? "friends-only" : "private"} profile.
        </p>
      </div>
    );
  }

  const isSelf = viewer?.id === user.id;
  const stats = profileStats(user);
  return (
    <ProfileCard
      stats={stats}
      badges={isSelf || user.show_badges === 1 ? badgesOf(user.id) : []}
      showRatings={isSelf || user.show_ratings === 1}
      showBadges={isSelf || user.show_badges === 1}
    />
  );
}
