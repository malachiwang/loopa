import Link from "next/link";
import { redirect } from "next/navigation";
import { currentUser } from "../../../lib/auth";
import { Panel, Pill } from "../../../components/ui";
import { CreateClubForm } from "./create-club-form";

export const dynamic = "force-dynamic";

export default async function NewClubPage() {
  const user = await currentUser();
  if (!user) redirect("/login?next=/clubs/new");
  return (
    <div className="club-narrow">
      <div className="club-heading">
        <div><h1>Create a club</h1><p className="muted small">Start a private leaderboard room for the damage.</p></div>
        <Pill tone="idle">Private</Pill>
      </div>
      <Panel><CreateClubForm /></Panel>
      <Link className="faint small" href="/clubs">← Back to clubs</Link>
    </div>
  );
}
