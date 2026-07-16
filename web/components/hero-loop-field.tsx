"use client";

// The landing-page Loop Field: a handful of large vinyl-groove loops behind
// the hero that lean gently toward the cursor on a damped spring, breathe
// slowly when idle, and emit one expanding loop when an empty patch of hero
// is clicked. Strictly decorative, strictly hero-local: the layer is
// pointer-events-none, clipped to the section, and everything is driven by
// refs + requestAnimationFrame — no React state on mousemove.

import { useEffect, useRef, useState, type ReactNode } from "react";

interface LoopSpec {
  x: number; // % of hero width
  y: number; // % of hero height
  size: number; // px
  rings: number[]; // stroke opacity per concentric groove
  breathe: number; // idle breathing duration (s)
  delay: number; // breathing stagger (s)
}

// Deterministic layout (SSR-safe): loops hug the edges so the headline and
// CTAs stay dominant; several bleed off the clipped layer like record edges.
const LOOPS: LoopSpec[] = [
  { x: 4, y: 22, size: 380, rings: [0.5, 0.28, 0.16], breathe: 9.5, delay: 0 },
  { x: 32, y: 102, size: 520, rings: [0.42, 0.24, 0.14], breathe: 11, delay: 1.8 },
  { x: 56, y: -4, size: 300, rings: [0.5, 0.3], breathe: 8, delay: 3.1 },
  { x: 82, y: 86, size: 620, rings: [0.36, 0.2, 0.12], breathe: 12.5, delay: 0.9 },
  { x: 99, y: 26, size: 440, rings: [0.46, 0.26, 0.15], breathe: 10, delay: 2.4 },
];

const PULL_RADIUS = 420; // px — beyond this a loop stays calm
const MAX_SHIFT = 24; // px — peak displacement for the nearest loop
const STIFFNESS = 0.05; // spring pull per frame
const DAMPING = 0.84; // <1 keeps it weighted with a hint of elasticity
const SETTLED = 0.05; // px/frame considered at rest

interface LoopState {
  x: number;
  y: number;
  vx: number;
  vy: number;
}

/// True when cursor-driven decoration should run at all: fine pointer with
/// hover, and motion not reduced by either the OS or Loopa's own appearance
/// setting (data-motion on <html>; "full" deliberately overrides the OS).
function cursorMotionAllowed(): boolean {
  if (typeof window === "undefined") return false;
  if (!window.matchMedia("(hover: hover) and (pointer: fine)").matches) return false;
  const attr = document.documentElement.dataset.motion;
  if (attr === "reduced") return false;
  if (attr === "full") return true;
  return !window.matchMedia("(prefers-reduced-motion: reduce)").matches;
}

export function HeroSection({ children }: { children: ReactNode }) {
  const sectionRef = useRef<HTMLElement>(null);
  const loopRefs = useRef<(HTMLDivElement | null)[]>([]);
  const states = useRef<LoopState[]>(LOOPS.map(() => ({ x: 0, y: 0, vx: 0, vy: 0 })));
  const pointer = useRef({ x: 0, y: 0, active: false });
  const raf = useRef(0);
  const enabled = useRef(false);
  const [ripples, setRipples] = useState<{ id: number; x: number; y: number }[]>([]);
  const rippleId = useRef(0);

  useEffect(() => {
    const fine = window.matchMedia("(hover: hover) and (pointer: fine)");
    const reduce = window.matchMedia("(prefers-reduced-motion: reduce)");

    const update = () => {
      enabled.current = cursorMotionAllowed();
      if (!enabled.current) {
        // Back to the static design: cancel the spring and clear transforms.
        if (raf.current) cancelAnimationFrame(raf.current);
        raf.current = 0;
        pointer.current.active = false;
        states.current.forEach((s) => {
          s.x = s.y = s.vx = s.vy = 0;
        });
        loopRefs.current.forEach((el) => {
          if (el) el.style.transform = "";
        });
      }
    };
    update();
    fine.addEventListener("change", update);
    reduce.addEventListener("change", update);
    return () => {
      fine.removeEventListener("change", update);
      reduce.removeEventListener("change", update);
      if (raf.current) cancelAnimationFrame(raf.current);
      raf.current = 0;
    };
  }, []);

  const step = () => {
    const section = sectionRef.current;
    if (!section) {
      raf.current = 0;
      return;
    }
    const rect = section.getBoundingClientRect();
    const p = pointer.current;
    let alive = p.active;

    LOOPS.forEach((spec, i) => {
      const st = states.current[i];
      const el = loopRefs.current[i];
      if (!el) return;

      let tx = 0;
      let ty = 0;
      if (p.active) {
        const cx = rect.left + (spec.x / 100) * rect.width;
        const cy = rect.top + (spec.y / 100) * rect.height;
        const dx = p.x - cx;
        const dy = p.y - cy;
        const dist = Math.hypot(dx, dy) || 1;
        const influence = Math.max(0, 1 - dist / PULL_RADIUS);
        const pull = influence * influence * MAX_SHIFT;
        tx = (dx / dist) * pull;
        ty = (dy / dist) * pull;
      }

      st.vx = (st.vx + (tx - st.x) * STIFFNESS) * DAMPING;
      st.vy = (st.vy + (ty - st.y) * STIFFNESS) * DAMPING;
      st.x += st.vx;
      st.y += st.vy;

      const mag = Math.hypot(st.x, st.y);
      if (mag > SETTLED || Math.abs(st.vx) + Math.abs(st.vy) > SETTLED) alive = true;

      // Displacement doubles as deformation: the loop stretches slightly
      // along its direction of travel, like a groove being tugged.
      const ang = Math.atan2(st.y, st.x);
      const squash = Math.min(mag / MAX_SHIFT, 1) * 0.045;
      el.style.transform =
        `translate(-50%, -50%) translate(${st.x.toFixed(2)}px, ${st.y.toFixed(2)}px) ` +
        `rotate(${ang.toFixed(3)}rad) scale(${(1 + squash).toFixed(4)}, ${(1 - squash).toFixed(4)}) rotate(${(-ang).toFixed(3)}rad)`;
    });

    raf.current = alive ? requestAnimationFrame(step) : 0;
  };

  const kick = () => {
    if (!raf.current) raf.current = requestAnimationFrame(step);
  };

  const onPointerMove = (e: React.PointerEvent) => {
    if (!enabled.current || e.pointerType === "touch") return;
    pointer.current.x = e.clientX;
    pointer.current.y = e.clientY;
    pointer.current.active = true;
    kick();
  };

  const onPointerLeave = () => {
    pointer.current.active = false;
    kick(); // let the springs settle back to rest, then the loop stops itself
  };

  const onClick = (e: React.MouseEvent) => {
    if (!enabled.current) return;
    const target = e.target as HTMLElement;
    // Only truly empty hero space ripples — never controls, links, or cards.
    if (target.closest("a, button, input, select, textarea, label, [role='button'], .magnetic-card, .demo-widget")) return;
    const section = sectionRef.current;
    if (!section) return;
    const rect = section.getBoundingClientRect();
    const id = ++rippleId.current;
    setRipples((prev) => [...prev.slice(-2), { id, x: e.clientX - rect.left, y: e.clientY - rect.top }]);
  };

  return (
    <section ref={sectionRef} className="hero-section" onPointerMove={onPointerMove} onPointerLeave={onPointerLeave} onClick={onClick}>
      <div className="hero-loop-field" aria-hidden="true">
        {LOOPS.map((loop, i) => (
          <div
            key={i}
            ref={(el) => {
              loopRefs.current[i] = el;
            }}
            className="hero-loop"
            style={{ left: `${loop.x}%`, top: `${loop.y}%`, width: loop.size, height: loop.size }}
          >
            <svg
              className="hero-loop-svg"
              viewBox="0 0 100 100"
              style={{ animationDuration: `${loop.breathe}s`, animationDelay: `-${loop.delay}s` }}
            >
              {loop.rings.map((opacity, j) => (
                <circle
                  key={j}
                  cx="50"
                  cy="50"
                  r={49 - j * 10.5}
                  fill="none"
                  stroke="var(--accent)"
                  strokeOpacity={opacity}
                  strokeWidth="1"
                  vectorEffect="non-scaling-stroke"
                />
              ))}
            </svg>
          </div>
        ))}
        {ripples.map((ripple) => (
          <span
            key={ripple.id}
            className="hero-ripple"
            style={{ left: ripple.x, top: ripple.y }}
            onAnimationEnd={() => setRipples((prev) => prev.filter((r) => r.id !== ripple.id))}
          />
        ))}
      </div>
      <div className="hero-content">{children}</div>
    </section>
  );
}
