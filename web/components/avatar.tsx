/// Profile pictures: an uploaded image when one exists, otherwise a
/// deterministic album-cover-style default — a warm-black square, waveform
/// bars, and a hue biased toward amber so every avatar belongs to the same
/// family while staying individually identifiable. No gray-initials sadness.
export interface AvatarUser {
  username: string;
  display_name: string | null;
  avatar_ext: string | null;
}

function hash(s: string): number {
  let h = 5381;
  for (let i = 0; i < s.length; i += 1) {
    h = (h * 33) ^ s.charCodeAt(i);
  }
  return h >>> 0;
}

export function Avatar({ user, size = 40, radius = "var(--radius-sm)" }: { user: AvatarUser; size?: number; radius?: number | string }) {
  if (user.avatar_ext) {
    return (
      // eslint-disable-next-line @next/next/no-img-element
      <img
        src={`/api/avatar/${user.username}`}
        alt={`@${user.username}`}
        width={size}
        height={size}
        style={{ borderRadius: radius, objectFit: "cover", display: "block", flex: "none", border: "1px solid var(--border)" }}
      />
    );
  }

  const h = hash(user.username);
  const hue = h % 360;
  const initial = (user.display_name ?? user.username).slice(0, 1).toUpperCase();
  // Five deterministic waveform bars, heights from the hash bits.
  const bars = Array.from({ length: 5 }, (_, i) => 22 + ((h >> (i * 5)) % 46));

  return (
    <svg
      width={size}
      height={size}
      viewBox="0 0 100 100"
      role="img"
      aria-label={`@${user.username}`}
      style={{ borderRadius: radius, display: "block", flex: "none", border: "1px solid var(--border)" }}
    >
      <rect width="100" height="100" fill="#120d09" />
      <rect width="100" height="100" fill={`hsl(${hue}, 34%, 13%)`} opacity="0.85" />
      <rect width="100" height="100" fill="rgba(249,138,52,0.06)" />
      {bars.map((height, i) => (
        <rect key={i} x={16 + i * 15} y={78 - height} width={8} height={height} rx={2} fill={`hsl(${(hue + 24) % 360}, 60%, ${44 + i * 4}%)`} opacity={0.9} />
      ))}
      <text x={12} y={94} fontSize={20} fontWeight={700} fill="#f3ece2" fontFamily="var(--font-mono)">
        {initial}
      </text>
    </svg>
  );
}
