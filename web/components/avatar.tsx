/// Profile pictures: an uploaded image when one exists, otherwise a
/// deterministic album-cover-style default — dark square, waveform bars, and
/// an accent hue derived from the username. No gray-initials sadness.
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

export function Avatar({ user, size = 40 }: { user: AvatarUser; size?: number }) {
  if (user.avatar_ext) {
    return (
      // eslint-disable-next-line @next/next/no-img-element
      <img
        src={`/api/avatar/${user.username}`}
        alt={`@${user.username}`}
        width={size}
        height={size}
        style={{ borderRadius: 6, objectFit: "cover", display: "block" }}
      />
    );
  }

  const h = hash(user.username);
  const hue = h % 360;
  const initial = (user.display_name ?? user.username).slice(0, 1).toUpperCase();
  // Five deterministic waveform bars, heights from the hash bits.
  const bars = Array.from({ length: 5 }, (_, i) => 22 + ((h >> (i * 5)) % 46));

  return (
    <svg width={size} height={size} viewBox="0 0 100 100" role="img" aria-label={`@${user.username}`} style={{ borderRadius: 6, display: "block" }}>
      <rect width="100" height="100" fill="#101014" />
      <rect width="100" height="100" fill={`hsl(${hue}, 45%, 14%)`} />
      {bars.map((height, i) => (
        <rect
          key={i}
          x={16 + i * 15}
          y={78 - height}
          width={8}
          height={height}
          rx={3}
          fill={`hsl(${hue}, 55%, ${42 + i * 4}%)`}
          opacity={0.85}
        />
      ))}
      <text x={12} y={94} fontSize={20} fontWeight={700} fill="#e6e8ec" fontFamily="ui-monospace, Menlo, monospace">
        {initial}
      </text>
    </svg>
  );
}
