import { redirect } from "next/navigation";

// The homepage owns the download story now.
export default function DownloadPage() {
  redirect("/#download");
}
