import type { CSSProperties } from "react";

type LogoProps = {
  size?: number;
  withWordmark?: boolean;
  tone?: "accent" | "text";
  style?: CSSProperties;
};

/// Loopa's loop + waveform mark from the design system: an open loop with a
/// playhead arrow and a four-bar equalizer inside. Pure vector, no external
/// font or image asset, so it stays sharp from the menu bar to a hero.
export function Logo({ size = 28, withWordmark = false, tone = "accent", style }: LogoProps) {
  const color = tone === "accent" ? "var(--accent)" : "var(--text-hi)";
  const mark = (
    <svg
      width={size}
      height={size}
      viewBox="0 0 40 40"
      fill="none"
      aria-hidden="true"
      focusable="false"
      style={{ display: "block", flex: "none" }}
    >
      <path d="M20 4a16 16 0 1 1-14.2 8.6" stroke={color} strokeWidth="3.2" strokeLinecap="round" />
      <path d="M4.2 6.6 5.8 12.6 11.4 10.2Z" fill={color} />
      <rect x="14" y="17" width="2.6" height="6" rx="1.3" fill={color} />
      <rect x="18.7" y="13" width="2.6" height="14" rx="1.3" fill={color} />
      <rect x="23.4" y="16" width="2.6" height="8" rx="1.3" fill={color} />
      <rect x="28.1" y="18.5" width="2.6" height="3" rx="1.3" fill={color} opacity="0.6" />
    </svg>
  );

  if (!withWordmark) return mark;
  return (
    <span className="logo" style={{ display: "inline-flex", alignItems: "center", gap: size * 0.34, ...style }}>
      {mark}
      <span
        style={{
          fontFamily: "var(--font-display)",
          fontWeight: 700,
          fontSize: size * 0.82,
          letterSpacing: "var(--tracking-tight)",
          color: "var(--text-hi)",
          lineHeight: 1,
        }}
      >
        loopa
      </span>
    </span>
  );
}
