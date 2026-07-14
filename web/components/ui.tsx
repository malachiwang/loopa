"use client";

// Loopa design-system primitives, ported from the Claude Design project
// ("Loopa Design System"). Dark, warm, sharp-cornered, glow-on-focal.
// The accent role is driven by --accent (and its --accent-* / --glow-accent
// family) so these components follow the active appearance theme instead of
// hardcoding amber; ember / steel / copper stay fixed as semantic-variety
// tones. Components: Button, Panel, StatPanel, ProgressBar, GradeChip, Badge,
// Tag, SegmentedControl, Input, Select, AgentGlyph — plus back-compat Pill/KpiGrid.

import {
  useEffect,
  useLayoutEffect,
  useRef,
  useState,
  type CSSProperties,
  type InputHTMLAttributes,
  type ReactNode,
  type SelectHTMLAttributes,
} from "react";

export type Tone = "amber" | "ember" | "steel" | "copper" | "neutral" | "success";

/* ============================================================ Button */

type ButtonVariant = "primary" | "secondary" | "ghost" | "danger";
type ButtonSize = "sm" | "md" | "lg";

const BTN_SIZES: Record<ButtonSize, { padding: string; fontSize: string; gap: number; height: number }> = {
  sm: { padding: "6px 12px", fontSize: "var(--text-sm)", gap: 6, height: 32 },
  md: { padding: "9px 16px", fontSize: "14px", gap: 8, height: 38 },
  lg: { padding: "12px 22px", fontSize: "var(--text-body)", gap: 9, height: 46 },
};

function btnPalette(variant: ButtonVariant, hover: boolean): CSSProperties {
  switch (variant) {
    case "secondary":
      return {
        background: hover ? "var(--surface-3)" : "var(--surface-2)",
        color: "var(--text-hi)",
        border: `1px solid ${hover ? "var(--border-strong)" : "var(--border)"}`,
        boxShadow: "var(--sheen-top)",
      };
    case "ghost":
      return {
        background: hover ? "var(--surface-2)" : "transparent",
        color: hover ? "var(--text-hi)" : "var(--muted)",
        border: "1px solid transparent",
      };
    case "danger":
      return {
        background: hover ? "rgba(228,74,46,0.14)" : "transparent",
        color: "var(--ember-400)",
        border: `1px solid ${hover ? "var(--ember-500)" : "var(--border-strong)"}`,
      };
    default:
      return {
        background: hover ? "var(--accent-strong)" : "var(--accent)",
        color: "var(--accent-ink)",
        border: "1px solid transparent",
        boxShadow: hover ? "var(--glow-md)" : "var(--glow-sm)",
      };
  }
}

export function Button({
  children,
  variant = "primary",
  size = "md",
  iconLeft,
  iconRight,
  full = false,
  disabled = false,
  as = "button",
  href,
  onClick,
  type = "button",
  title,
  ariaLabel,
  download,
  style,
}: {
  children?: ReactNode;
  variant?: ButtonVariant;
  size?: ButtonSize;
  iconLeft?: ReactNode;
  iconRight?: ReactNode;
  full?: boolean;
  disabled?: boolean;
  as?: "button" | "a";
  href?: string;
  onClick?: () => void;
  type?: "button" | "submit" | "reset";
  title?: string;
  ariaLabel?: string;
  download?: boolean;
  style?: CSSProperties;
}) {
  const [hover, setHover] = useState(false);
  const [active, setActive] = useState(false);
  const s = BTN_SIZES[size] ?? BTN_SIZES.md;
  const pal = btnPalette(variant, hover && !disabled);

  const styles: CSSProperties = {
    display: full ? "flex" : "inline-flex",
    width: full ? "100%" : undefined,
    alignItems: "center",
    justifyContent: "center",
    gap: s.gap,
    padding: s.padding,
    minHeight: s.height,
    fontFamily: "var(--font-display)",
    fontWeight: 600,
    fontSize: s.fontSize,
    letterSpacing: "var(--tracking-snug)",
    borderRadius: "var(--radius-xs)",
    cursor: disabled ? "not-allowed" : "pointer",
    opacity: disabled ? 0.45 : 1,
    textDecoration: "none",
    whiteSpace: "nowrap",
    transform: active && !disabled ? "translateY(1px)" : "translateY(0)",
    transition:
      "background var(--dur-fast) var(--ease), box-shadow var(--dur-fast) var(--ease), transform var(--dur-fast) var(--ease), color var(--dur-fast) var(--ease), border-color var(--dur-fast) var(--ease)",
    ...pal,
    ...style,
  };

  const handlers = {
    onMouseEnter: () => setHover(true),
    onMouseLeave: () => {
      setHover(false);
      setActive(false);
    },
    onMouseDown: () => setActive(true),
    onMouseUp: () => setActive(false),
  };

  const content = (
    <>
      {iconLeft && <span style={{ display: "inline-flex", flex: "none" }}>{iconLeft}</span>}
      {children != null && <span>{children}</span>}
      {iconRight && <span style={{ display: "inline-flex", flex: "none" }}>{iconRight}</span>}
    </>
  );

  if (as === "a") {
    return (
      <a
        href={disabled ? undefined : href}
        style={styles}
        aria-disabled={disabled}
        aria-label={ariaLabel}
        title={title}
        download={download}
        onClick={disabled ? undefined : onClick}
        {...handlers}
      >
        {content}
      </a>
    );
  }
  return (
    <button
      type={type}
      disabled={disabled}
      style={styles}
      aria-label={ariaLabel}
      title={title}
      onClick={disabled ? undefined : onClick}
      {...handlers}
    >
      {content}
    </button>
  );
}

/* ============================================================ Panel */

type PanelVariant = "flat" | "raised" | "feature";

export function Panel({
  children,
  variant = "flat",
  padding = 20,
  glow = false,
  header,
  eyebrow,
  className,
  style,
}: {
  children?: ReactNode;
  variant?: PanelVariant;
  padding?: number | string;
  glow?: boolean;
  header?: ReactNode;
  eyebrow?: ReactNode;
  className?: string;
  style?: CSSProperties;
}) {
  let skin: CSSProperties;
  if (variant === "feature") {
    skin = {
      background: "linear-gradient(160deg, var(--accent-soft), transparent 58%), var(--surface-1)",
      border: "1px solid var(--accent-line)",
      boxShadow: glow ? "var(--glow-md), var(--shadow-2)" : "var(--shadow-2)",
    };
  } else if (variant === "raised") {
    skin = {
      background: "var(--surface-2)",
      border: "1px solid var(--border-strong)",
      boxShadow: glow ? "var(--glow-sm), var(--shadow-2)" : "var(--shadow-2), var(--sheen-top)",
    };
  } else {
    skin = {
      background: "var(--surface-1)",
      border: "1px solid var(--border)",
      boxShadow: glow ? "var(--glow-sm)" : "var(--shadow-1)",
    };
  }

  return (
    <div
      className={className}
      style={{ position: "relative", borderRadius: "var(--radius-lg)", padding, ...skin, ...style }}
    >
      {(eyebrow || header) && (
        <div style={{ marginBottom: 14 }}>
          {eyebrow && (
            <div
              style={{
                fontFamily: "var(--font-mono)",
                fontSize: "var(--text-label)",
                textTransform: "uppercase",
                letterSpacing: "var(--tracking-label)",
                color: "var(--accent-text)",
                marginBottom: header ? 6 : 0,
              }}
            >
              {eyebrow}
            </div>
          )}
          {header && (
            <div
              style={{
                fontFamily: "var(--font-display)",
                fontWeight: 700,
                fontSize: "var(--text-h2)",
                color: "var(--text-hi)",
                letterSpacing: "var(--tracking-tight)",
              }}
            >
              {header}
            </div>
          )}
        </div>
      )}
      {children}
    </div>
  );
}

/* ============================================================ StatPanel */

export interface StatItem {
  label: ReactNode;
  value: ReactNode;
  sub?: ReactNode;
  tone?: "amber" | "ember" | "steel" | "copper";
  featured?: boolean;
  index?: string;
}

const STAT_TONE: Record<NonNullable<StatItem["tone"]>, string> = {
  amber: "var(--accent-text)",
  ember: "var(--ember-400)",
  steel: "var(--steel-300)",
  copper: "var(--copper-300)",
};

function pad2(n: number | string): string {
  const s = String(n);
  return s.length < 2 ? "0" + s : s;
}

function StatColumn({ item, idx, first }: { item: StatItem; idx: number; first: boolean }) {
  const { label, value, sub, tone = "amber", featured = false } = item;
  const index = item.index != null ? item.index : pad2(idx + 1);
  const [hover, setHover] = useState(false);
  const [pos, setPos] = useState({ x: 50, y: 20 });
  const toneColor = STAT_TONE[tone] || STAT_TONE.amber;

  const onMove = (e: React.MouseEvent<HTMLDivElement>) => {
    if (!featured) return;
    const r = e.currentTarget.getBoundingClientRect();
    setPos({ x: ((e.clientX - r.left) / r.width) * 100, y: ((e.clientY - r.top) / r.height) * 100 });
  };

  const bg = featured
    ? `radial-gradient(360px 300px at ${pos.x}% ${pos.y}%, var(--accent-strong), var(--accent) 46%, color-mix(in srgb, var(--accent) 76%, #000))`
    : hover
    ? "var(--surface-2)"
    : "transparent";

  const fg = featured ? "var(--accent-ink)" : "var(--text-hi)";
  const ghostColor = featured ? "color-mix(in srgb, var(--accent-ink) 14%, transparent)" : hover ? "var(--surface-4)" : "var(--surface-3)";

  return (
    <div
      onMouseEnter={() => setHover(true)}
      onMouseLeave={() => setHover(false)}
      onMouseMove={onMove}
      style={{
        position: "relative",
        flex: "1 1 0",
        minWidth: 130,
        overflow: "hidden",
        padding: "18px 20px 20px",
        minHeight: 170,
        display: "flex",
        flexDirection: "column",
        background: bg,
        borderLeft: first ? "none" : "1px solid var(--border)",
        transition: "background var(--dur-med) var(--ease)",
        cursor: "default",
      }}
    >
      <span
        aria-hidden="true"
        style={{
          position: "absolute",
          top: 0,
          left: 0,
          height: 2,
          width: featured || hover ? "100%" : "0%",
          background: featured ? "var(--accent-ink)" : toneColor,
          opacity: featured ? 0.32 : 1,
          transition: "width var(--dur-med) var(--ease)",
        }}
      />
      <span
        aria-hidden="true"
        style={{
          position: "absolute",
          top: hover ? "-0.30em" : "-0.24em",
          right: hover ? "-0.05em" : "-0.01em",
          fontFamily: "var(--font-display)",
          fontWeight: 700,
          fontSize: 150,
          lineHeight: 1,
          letterSpacing: "-0.05em",
          fontVariantNumeric: "tabular-nums",
          color: ghostColor,
          pointerEvents: "none",
          userSelect: "none",
          transition: "top var(--dur-med) var(--ease), right var(--dur-med) var(--ease), color var(--dur-med) var(--ease)",
        }}
      >
        {index}
      </span>
      <span
        style={{
          position: "relative",
          fontFamily: "var(--font-mono)",
          fontSize: "var(--text-label)",
          letterSpacing: "var(--tracking-label)",
          textTransform: "uppercase",
          color: featured ? "color-mix(in srgb, var(--accent-ink) 68%, transparent)" : "var(--muted)",
        }}
      >
        {index}
      </span>
      <span
        style={{
          position: "relative",
          marginTop: "auto",
          fontFamily: "var(--font-display)",
          fontWeight: 700,
          fontSize: 40,
          lineHeight: 1,
          letterSpacing: "var(--tracking-tight)",
          fontVariantNumeric: "tabular-nums",
          color: fg,
          transform: hover ? "translateY(-2px)" : "translateY(0)",
          transition: "transform var(--dur-med) var(--ease)",
        }}
      >
        {value}
      </span>
      <span
        style={{
          position: "relative",
          marginTop: 8,
          fontFamily: "var(--font-mono)",
          fontSize: "var(--text-sm)",
          textTransform: "uppercase",
          letterSpacing: "var(--tracking-wide)",
          color: featured ? "color-mix(in srgb, var(--accent-ink) 82%, transparent)" : "var(--text)",
        }}
      >
        {label}
      </span>
      {sub != null && (
        <span
          style={{
            position: "relative",
            marginTop: 6,
            fontFamily: "var(--font-mono)",
            fontSize: 12,
            lineHeight: 1.4,
            color: featured ? "color-mix(in srgb, var(--accent-ink) 60%, transparent)" : "var(--faint)",
          }}
        >
          {sub}
        </span>
      )}
    </div>
  );
}

export function StatPanel({ items = [], style }: { items?: StatItem[]; style?: CSSProperties }) {
  return (
    <div
      style={{
        display: "flex",
        flexWrap: "wrap",
        border: "1px solid var(--border)",
        borderRadius: "var(--radius-sm)",
        overflow: "hidden",
        background: "var(--surface-1)",
        boxShadow: "var(--shadow-2)",
        ...style,
      }}
    >
      {items.map((item, i) => (
        <StatColumn key={i} item={item} idx={i} first={i === 0} />
      ))}
    </div>
  );
}

/* ============================================================ ProgressBar */

const PROGRESS_FILL: Record<string, string> = {
  amber: "linear-gradient(90deg, var(--accent), var(--accent-strong))",
  ember: "linear-gradient(90deg, var(--ember-600), var(--ember-400))",
  steel: "linear-gradient(90deg, var(--steel-500), var(--steel-300))",
  copper: "linear-gradient(90deg, var(--copper-600), var(--copper-300))",
  muted: "linear-gradient(90deg, var(--faint), var(--muted))",
};

export function ProgressBar({
  value = 0,
  max = 100,
  tone = "amber",
  height = 6,
  animated = true,
  showValue = false,
  label,
  valueLabel,
  style,
}: {
  value?: number;
  max?: number;
  tone?: "amber" | "ember" | "steel" | "copper" | "muted";
  height?: number;
  animated?: boolean;
  showValue?: boolean;
  label?: ReactNode;
  valueLabel?: ReactNode;
  style?: CSSProperties;
}) {
  const pct = Math.max(0, Math.min(100, (value / max) * 100));
  const [w, setW] = useState(animated ? 0 : pct);

  useEffect(() => {
    if (!animated) {
      setW(pct);
      return;
    }
    const id = requestAnimationFrame(() => requestAnimationFrame(() => setW(pct)));
    return () => cancelAnimationFrame(id);
  }, [pct, animated]);

  return (
    <div style={{ display: "flex", flexDirection: "column", gap: 6, width: "100%", ...style }}>
      {(label || showValue) && (
        <div style={{ display: "flex", justifyContent: "space-between", alignItems: "baseline", gap: 8 }}>
          {label && <span className="loopa-label">{label}</span>}
          {showValue && (
            <span style={{ fontFamily: "var(--font-mono)", fontSize: "var(--text-sm)", fontVariantNumeric: "tabular-nums", color: "var(--text)" }}>
              {valueLabel ?? `${Math.round(pct)}`}
            </span>
          )}
        </div>
      )}
      <div
        role="progressbar"
        aria-valuenow={value}
        aria-valuemax={max}
        style={{
          position: "relative",
          height,
          width: "100%",
          background: "var(--surface-3)",
          borderRadius: "999px",
          overflow: "hidden",
          boxShadow: "inset 0 0 0 1px rgba(0,0,0,0.35)",
        }}
      >
        <div
          style={{
            position: "absolute",
            inset: 0,
            width: `${w}%`,
            background: PROGRESS_FILL[tone] ?? PROGRESS_FILL.amber,
            borderRadius: "999px",
            transition: "width var(--dur-slow) var(--ease-out)",
            boxShadow: tone === "amber" ? "0 0 12px var(--glow-accent)" : "none",
          }}
        />
      </div>
    </div>
  );
}

/* ============================================================ GradeChip */

type Grade = "S" | "A" | "B" | "C" | "D" | "?";

const GRADES: Record<Grade, { fg: string; bg: string; line: string; glow: boolean }> = {
  S: { fg: "var(--accent-text)", bg: "var(--accent-soft)", line: "var(--accent-line)", glow: true },
  A: { fg: "var(--accent-text)", bg: "var(--accent-soft)", line: "var(--accent-line)", glow: false },
  B: { fg: "var(--copper-300)", bg: "rgba(192,124,74,0.13)", line: "rgba(192,124,74,0.45)", glow: false },
  C: { fg: "var(--steel-300)", bg: "rgba(107,161,222,0.11)", line: "rgba(107,161,222,0.4)", glow: false },
  D: { fg: "var(--muted)", bg: "var(--surface-3)", line: "var(--border-strong)", glow: false },
  "?": { fg: "var(--faint)", bg: "transparent", line: "var(--border-strong)", glow: false },
};

const GRADE_SIZES = { sm: 24, md: 30, lg: 40 };

export function GradeChip({
  grade = "?",
  size = "md",
  label,
  style,
}: {
  grade?: string;
  size?: "sm" | "md" | "lg";
  label?: ReactNode;
  style?: CSSProperties;
}) {
  const g = GRADES[grade as Grade] ?? GRADES["?"];
  const box = GRADE_SIZES[size] ?? GRADE_SIZES.md;
  const chip = (
    <span
      style={{
        width: box,
        height: box,
        flex: "none",
        display: "inline-flex",
        alignItems: "center",
        justifyContent: "center",
        borderRadius: "var(--radius-sm)",
        background: g.bg,
        border: `1px solid ${g.line}`,
        color: g.fg,
        fontFamily: "var(--font-display)",
        fontWeight: 700,
        fontSize: box * 0.5,
        letterSpacing: "-0.02em",
        boxShadow: g.glow ? "var(--glow-sm)" : "none",
      }}
    >
      {grade}
    </span>
  );
  if (!label) return chip;
  return (
    <span style={{ display: "inline-flex", alignItems: "center", gap: 10, ...style }}>
      {chip}
      <span style={{ fontFamily: "var(--font-sans)", fontSize: "var(--text-sm)", color: "var(--text)" }}>{label}</span>
    </span>
  );
}

/* ============================================================ Badge */

export function Badge({
  name,
  description,
  glyph,
  locked = false,
  size = "md",
  style,
}: {
  name: ReactNode;
  description?: string;
  glyph?: string;
  locked?: boolean;
  size?: "sm" | "md";
  style?: CSSProperties;
}) {
  const dims =
    size === "sm"
      ? { tile: 24, font: "var(--text-sm)", pad: "4px 10px 4px 4px", gap: 8 }
      : { tile: 30, font: "14px", pad: "5px 12px 5px 5px", gap: 10 };
  const initial = (glyph ?? (typeof name === "string" ? name : "?") ?? "?").toString().slice(0, 1).toUpperCase();

  return (
    <span
      title={description}
      style={{
        display: "inline-flex",
        alignItems: "center",
        gap: dims.gap,
        padding: dims.pad,
        borderRadius: "var(--radius-md)",
        background: locked ? "var(--surface-1)" : "var(--surface-2)",
        border: `1px solid ${locked ? "var(--border)" : "var(--border-strong)"}`,
        boxShadow: locked ? "none" : "var(--sheen-top)",
        opacity: locked ? 0.55 : 1,
        maxWidth: "100%",
        ...style,
      }}
    >
      <span
        aria-hidden="true"
        style={{
          width: dims.tile,
          height: dims.tile,
          flex: "none",
          display: "inline-flex",
          alignItems: "center",
          justifyContent: "center",
          borderRadius: "var(--radius-xs)",
          fontFamily: "var(--font-display)",
          fontWeight: 700,
          fontSize: dims.tile * 0.46,
          color: locked ? "var(--faint)" : "var(--accent-ink)",
          background: locked ? "var(--surface-3)" : "linear-gradient(140deg, var(--accent-strong), var(--accent))",
          boxShadow: locked ? "none" : "var(--glow-sm)",
        }}
      >
        {locked ? "○" : initial}
      </span>
      <span
        style={{
          fontFamily: "var(--font-sans)",
          fontSize: dims.font,
          fontWeight: 600,
          color: locked ? "var(--faint)" : "var(--text-hi)",
          whiteSpace: "nowrap",
          overflow: "hidden",
          textOverflow: "ellipsis",
        }}
      >
        {name}
      </span>
    </span>
  );
}

/* ============================================================ Tag */

type TagVariant = "soft" | "solid" | "outline";

const TAG_TONES: Record<Tone, { fg: string; line: string; soft: string; solidBg: string; solidFg: string }> = {
  neutral: { fg: "var(--muted)", line: "var(--border-strong)", soft: "var(--surface-3)", solidBg: "var(--surface-4)", solidFg: "var(--text-hi)" },
  amber: { fg: "var(--accent-text)", line: "var(--accent-line)", soft: "var(--accent-soft)", solidBg: "var(--accent)", solidFg: "var(--accent-ink)" },
  ember: { fg: "var(--ember-400)", line: "rgba(228,74,46,0.5)", soft: "rgba(228,74,46,0.13)", solidBg: "var(--ember-500)", solidFg: "#1a0a06" },
  steel: { fg: "var(--steel-300)", line: "rgba(107,161,222,0.5)", soft: "rgba(107,161,222,0.12)", solidBg: "var(--steel-500)", solidFg: "#07101c" },
  copper: { fg: "var(--copper-300)", line: "rgba(192,124,74,0.5)", soft: "rgba(192,124,74,0.14)", solidBg: "var(--copper-500)", solidFg: "#160d06" },
  success: { fg: "var(--success)", line: "rgba(95,184,122,0.5)", soft: "rgba(95,184,122,0.13)", solidBg: "var(--success)", solidFg: "#06160c" },
};

export function Tag({
  children,
  tone = "neutral",
  variant = "soft",
  dot = false,
  iconLeft,
  size = "md",
  style,
}: {
  children?: ReactNode;
  tone?: Tone;
  variant?: TagVariant;
  dot?: boolean;
  iconLeft?: ReactNode;
  size?: "sm" | "md";
  style?: CSSProperties;
}) {
  const t = TAG_TONES[tone] ?? TAG_TONES.neutral;
  const dims = size === "sm" ? { padding: "2px 8px", fontSize: "11px", gap: 5 } : { padding: "3px 10px", fontSize: "var(--text-sm)", gap: 6 };

  let skin: CSSProperties;
  if (variant === "solid") skin = { background: t.solidBg, color: t.solidFg, border: "1px solid transparent" };
  else if (variant === "outline") skin = { background: "transparent", color: t.fg, border: `1px solid ${t.line}` };
  else skin = { background: t.soft, color: t.fg, border: `1px solid ${t.line}` };

  return (
    <span
      style={{
        display: "inline-flex",
        alignItems: "center",
        gap: dims.gap,
        padding: dims.padding,
        fontFamily: "var(--font-mono)",
        fontSize: dims.fontSize,
        fontWeight: variant === "solid" ? 700 : 400,
        letterSpacing: "0.01em",
        lineHeight: 1.35,
        borderRadius: "var(--radius-sm)",
        whiteSpace: "nowrap",
        ...skin,
        ...style,
      }}
    >
      {dot && <span style={{ width: 6, height: 6, borderRadius: "999px", background: "currentColor", flex: "none" }} />}
      {iconLeft && <span style={{ display: "inline-flex", flex: "none" }}>{iconLeft}</span>}
      {children}
    </span>
  );
}

/* ============================================================ Input */

export function Input({
  label,
  iconLeft,
  hint,
  error,
  full = true,
  labelStyle,
  wrapperStyle,
  ...rest
}: {
  label?: ReactNode;
  iconLeft?: ReactNode;
  hint?: ReactNode;
  error?: ReactNode;
  full?: boolean;
  labelStyle?: CSSProperties;
  wrapperStyle?: CSSProperties;
} & InputHTMLAttributes<HTMLInputElement>) {
  const [focus, setFocus] = useState(false);
  const borderColor = error ? "var(--ember-500)" : focus ? "var(--accent)" : "var(--border-strong)";
  const disabled = rest.disabled;

  return (
    <label style={{ display: full ? "block" : "inline-block", width: full ? "100%" : undefined, ...wrapperStyle }}>
      {label && (
        <span
          style={{
            display: "block",
            fontFamily: "var(--font-mono)",
            fontSize: "var(--text-label)",
            textTransform: "uppercase",
            letterSpacing: "var(--tracking-label)",
            color: "var(--muted)",
            marginBottom: 7,
            ...labelStyle,
          }}
        >
          {label}
        </span>
      )}
      <span
        style={{
          display: "flex",
          alignItems: "center",
          gap: 9,
          background: "var(--surface-0)",
          border: `1px solid ${borderColor}`,
          borderRadius: "var(--radius-md)",
          padding: "0 12px",
          boxShadow: focus ? "0 0 0 3px var(--glow-accent-soft)" : "none",
          transition: "border-color var(--dur-fast) var(--ease), box-shadow var(--dur-fast) var(--ease)",
          opacity: disabled ? 0.5 : 1,
        }}
      >
        {iconLeft && <span style={{ display: "inline-flex", color: "var(--faint)", flex: "none" }}>{iconLeft}</span>}
        <input
          {...rest}
          onFocus={(e) => {
            setFocus(true);
            rest.onFocus?.(e);
          }}
          onBlur={(e) => {
            setFocus(false);
            rest.onBlur?.(e);
          }}
          style={{
            flex: 1,
            minWidth: 0,
            maxWidth: "none",
            background: "transparent",
            border: "none",
            outline: "none",
            color: "var(--text-hi)",
            fontFamily: "var(--font-sans)",
            fontSize: "14px",
            padding: "10px 0",
            boxShadow: "none",
          }}
        />
      </span>
      {(hint || error) && (
        <span
          style={{
            display: "block",
            fontFamily: "var(--font-mono)",
            fontSize: "12px",
            color: error ? "var(--ember-400)" : "var(--faint)",
            marginTop: 6,
          }}
        >
          {error || hint}
        </span>
      )}
    </label>
  );
}

/* ============================================================ Select */

type SelectOption = string | { value: string; label: string };

export function Select({
  label,
  options = [],
  full = true,
  wrapperStyle,
  ...rest
}: {
  label?: ReactNode;
  options?: SelectOption[];
  full?: boolean;
  wrapperStyle?: CSSProperties;
} & SelectHTMLAttributes<HTMLSelectElement>) {
  const [focus, setFocus] = useState(false);
  const opts = options.map((o) => (typeof o === "string" ? { value: o, label: o } : o));

  return (
    <label style={{ display: full ? "block" : "inline-block", width: full ? "100%" : undefined, ...wrapperStyle }}>
      {label && (
        <span
          style={{
            display: "block",
            fontFamily: "var(--font-mono)",
            fontSize: "var(--text-label)",
            textTransform: "uppercase",
            letterSpacing: "var(--tracking-label)",
            color: "var(--muted)",
            marginBottom: 7,
          }}
        >
          {label}
        </span>
      )}
      <span style={{ position: "relative", display: "block" }}>
        <select
          {...rest}
          onFocus={(e) => {
            setFocus(true);
            rest.onFocus?.(e);
          }}
          onBlur={(e) => {
            setFocus(false);
            rest.onBlur?.(e);
          }}
          style={{
            appearance: "none",
            WebkitAppearance: "none",
            width: "100%",
            maxWidth: "none",
            background: "var(--surface-0)",
            border: `1px solid ${focus ? "var(--accent)" : "var(--border-strong)"}`,
            borderRadius: "var(--radius-md)",
            color: "var(--text-hi)",
            fontFamily: "var(--font-sans)",
            fontSize: "14px",
            padding: "10px 36px 10px 12px",
            cursor: rest.disabled ? "not-allowed" : "pointer",
            outline: "none",
            boxShadow: focus ? "0 0 0 3px var(--glow-accent-soft)" : "none",
            opacity: rest.disabled ? 0.5 : 1,
            transition: "border-color var(--dur-fast) var(--ease), box-shadow var(--dur-fast) var(--ease)",
          }}
        >
          {opts.map((o) => (
            <option key={o.value} value={o.value} style={{ background: "var(--surface-2)", color: "var(--text-hi)" }}>
              {o.label}
            </option>
          ))}
        </select>
        <span
          aria-hidden="true"
          style={{ position: "absolute", right: 12, top: "50%", transform: "translateY(-50%)", color: "var(--muted)", pointerEvents: "none", fontSize: 11 }}
        >
          {"▾"}
        </span>
      </span>
    </label>
  );
}

/* ============================================================ SegmentedControl */

export interface SegmentOption {
  value: string;
  label: ReactNode;
  icon?: ReactNode;
  count?: number;
}

export function SegmentedControl({
  options = [],
  value,
  onChange,
  size = "md",
  full = false,
  style,
}: {
  options: SegmentOption[];
  value: string;
  onChange?: (value: string) => void;
  size?: "sm" | "md";
  full?: boolean;
  style?: CSSProperties;
}) {
  const trackRef = useRef<HTMLDivElement>(null);
  const btnRefs = useRef<Record<string, HTMLButtonElement | null>>({});
  const [ind, setInd] = useState({ left: 0, width: 0, ready: false });

  useLayoutEffect(() => {
    const measure = () => {
      const track = trackRef.current;
      const active = btnRefs.current[value];
      if (!track || !active) return;
      setInd({ left: active.offsetLeft, width: active.offsetWidth, ready: true });
    };
    measure();
    const track = trackRef.current;
    if (!track) return;
    const ro = new ResizeObserver(measure);
    ro.observe(track);
    const t = setTimeout(measure, 260);
    return () => {
      ro.disconnect();
      clearTimeout(t);
    };
  }, [value, options.length]);

  const pad = size === "sm" ? "6px 12px" : "8px 15px";
  const font = size === "sm" ? "var(--text-sm)" : "14px";

  return (
    <div
      ref={trackRef}
      role="tablist"
      style={{
        position: "relative",
        display: full ? "grid" : "inline-grid",
        gridAutoFlow: "column",
        gridAutoColumns: full ? "1fr" : "max-content",
        width: full ? "100%" : "fit-content",
        padding: 4,
        gap: 2,
        background: "var(--surface-1)",
        border: "1px solid var(--border)",
        borderRadius: "var(--radius-md)",
        boxShadow: "var(--sheen-top)",
        ...style,
      }}
    >
      <span
        aria-hidden="true"
        style={{
          position: "absolute",
          top: 4,
          bottom: 4,
          left: ind.left,
          width: ind.width,
          borderRadius: "var(--radius-sm)",
          background: "var(--accent)",
          border: "1px solid transparent",
          boxShadow: "var(--glow-sm)",
          opacity: ind.ready ? 1 : 0,
          transition: "left var(--dur-med) var(--ease-out), width var(--dur-med) var(--ease-out), opacity var(--dur-fast) var(--ease)",
          zIndex: 0,
        }}
      />
      {options.map((o) => {
        const active = o.value === value;
        return (
          <button
            key={o.value}
            ref={(el) => {
              btnRefs.current[o.value] = el;
            }}
            role="tab"
            aria-selected={active}
            type="button"
            onClick={() => onChange && onChange(o.value)}
            style={{
              position: "relative",
              zIndex: 1,
              display: "inline-flex",
              alignItems: "center",
              justifyContent: "center",
              gap: 7,
              padding: pad,
              background: "transparent",
              border: "none",
              cursor: "pointer",
              borderRadius: "var(--radius-sm)",
              fontFamily: "var(--font-display)",
              fontSize: font,
              fontWeight: active ? 600 : 500,
              letterSpacing: "var(--tracking-snug)",
              color: active ? "var(--accent-ink)" : "var(--muted)",
              whiteSpace: "nowrap",
              boxShadow: "none",
              transition: "color var(--dur-fast) var(--ease)",
            }}
            onMouseEnter={(e) => {
              if (!active) e.currentTarget.style.color = "var(--text-hi)";
            }}
            onMouseLeave={(e) => {
              if (!active) e.currentTarget.style.color = "var(--muted)";
            }}
          >
            {o.icon && <span style={{ display: "inline-flex", flex: "none" }}>{o.icon}</span>}
            {o.label}
            {o.count != null && (
              <span style={{ fontFamily: "var(--font-mono)", fontSize: "0.8em", color: active ? "color-mix(in srgb, var(--accent-ink) 72%, transparent)" : "var(--faint)", fontVariantNumeric: "tabular-nums" }}>
                {o.count}
              </span>
            )}
          </button>
        );
      })}
    </div>
  );
}

/* ============================================================ AgentGlyph */

export type AgentKey = "claude" | "codex" | "gemini" | "grok" | "manual" | "unknown";

const AGENTS: Record<AgentKey, { label: string; short: string; mono: string; hue: string }> = {
  claude: { label: "Claude Code", short: "Claude", mono: "C", hue: "var(--agent-claude)" },
  codex: { label: "Codex", short: "Codex", mono: "X", hue: "var(--agent-codex)" },
  gemini: { label: "Gemini CLI", short: "Gemini", mono: "G", hue: "var(--agent-gemini)" },
  grok: { label: "Grok", short: "Grok", mono: "K", hue: "var(--agent-grok)" },
  manual: { label: "Manual", short: "Manual", mono: "M", hue: "var(--muted)" },
  unknown: { label: "Unknown", short: "Unknown", mono: "?", hue: "var(--faint)" },
};

export function AgentGlyph({
  agent = "claude",
  size = 24,
  withLabel = false,
  connected,
  style,
}: {
  agent?: string;
  size?: number;
  withLabel?: boolean;
  connected?: boolean;
  style?: CSSProperties;
}) {
  const a = AGENTS[agent as AgentKey] ?? AGENTS.unknown;
  const tile = (
    <span
      aria-hidden={withLabel ? "true" : undefined}
      style={{
        width: size,
        height: size,
        flex: "none",
        display: "inline-flex",
        alignItems: "center",
        justifyContent: "center",
        borderRadius: "var(--radius-sm)",
        background: "var(--surface-3)",
        border: "1px solid var(--border-strong)",
        color: a.hue,
        fontFamily: "var(--font-mono)",
        fontWeight: 700,
        fontSize: size * 0.5,
        lineHeight: 1,
        boxShadow: "var(--sheen-top)",
        position: "relative",
      }}
    >
      {a.mono}
      {connected != null && (
        <span
          style={{
            position: "absolute",
            right: -2,
            bottom: -2,
            width: Math.max(7, size * 0.28),
            height: Math.max(7, size * 0.28),
            borderRadius: "999px",
            background: connected ? "var(--success)" : "var(--faint)",
            border: "2px solid var(--surface-1)",
          }}
        />
      )}
    </span>
  );

  if (!withLabel) return tile;
  return (
    <span style={{ display: "inline-flex", alignItems: "center", gap: 8, ...style }}>
      {tile}
      <span style={{ fontFamily: "var(--font-sans)", fontSize: "var(--text-sm)", fontWeight: 500, color: "var(--text)" }}>{a.label}</span>
    </span>
  );
}

/* ============================================================ back-compat */

// Older screens import Pill / KpiGrid. Pill now renders as a sharp Tag-style
// chip via the .pill class; KpiGrid stays for any page still using it.
export function Pill({
  children,
  tone,
  active = false,
  title,
}: {
  children: ReactNode;
  tone?: "accent" | "paused" | "working" | "idle";
  active?: boolean;
  title?: string;
}) {
  const classes = ["pill", tone ? `tone-${tone}` : "", active ? "active" : ""].filter(Boolean).join(" ");
  return (
    <span className={classes} title={title}>
      {children}
    </span>
  );
}

export function KpiGrid({ items }: { items: Array<{ label: string; value: ReactNode; sub?: ReactNode }> }) {
  return (
    <div className="kpis">
      {items.map((item) => (
        <div className="kpi" key={item.label}>
          <div className="label">{item.label}</div>
          <div className="value">{item.value}</div>
          {item.sub != null && <div className="sub">{item.sub}</div>}
        </div>
      ))}
    </div>
  );
}
