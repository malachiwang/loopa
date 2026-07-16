"use client";

// Magnetic proximity wrapper for the landing page's important cards: as the
// cursor approaches, the card lifts a few pixels, tilts no more than ~1.5°,
// and gains a faint accent glow — all on a damped spring, all transform-only
// (no layout shift), and it never chases the cursor. Disabled for touch,
// coarse pointers, and reduced motion (OS or Loopa's appearance setting).

import { useEffect, useRef, type CSSProperties, type ReactNode } from "react";

const PROXIMITY = 150; // px beyond the card edge where it starts to notice
const MAX_TILT = 1.5; // deg
const MAX_LIFT = 3; // px
const LERP = 0.13; // smooth critically-damped feel: tactile, not floaty
const SETTLED = 0.01;

function cursorMotionAllowed(): boolean {
  if (typeof window === "undefined") return false;
  if (!window.matchMedia("(hover: hover) and (pointer: fine)").matches) return false;
  const attr = document.documentElement.dataset.motion;
  if (attr === "reduced") return false;
  if (attr === "full") return true;
  return !window.matchMedia("(prefers-reduced-motion: reduce)").matches;
}

export function MagneticCard({ children, fit = false, style }: { children: ReactNode; fit?: boolean; style?: CSSProperties }) {
  const ref = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const el = ref.current;
    if (!el) return;

    let raf = 0;
    let attached = false;
    const pointer = { x: -1e4, y: -1e4 };
    const state = { rx: 0, ry: 0, lift: 0, glow: 0 };

    const reset = () => {
      state.rx = state.ry = state.lift = state.glow = 0;
      el.style.transform = "";
      el.style.removeProperty("--card-glow");
    };

    const step = () => {
      const rect = el.getBoundingClientRect();
      const nearestX = Math.min(Math.max(pointer.x, rect.left), rect.right);
      const nearestY = Math.min(Math.max(pointer.y, rect.top), rect.bottom);
      const distance = Math.hypot(pointer.x - nearestX, pointer.y - nearestY);
      const prox = distance >= PROXIMITY ? 0 : 1 - distance / PROXIMITY;

      const cx = rect.left + rect.width / 2;
      const cy = rect.top + rect.height / 2;
      const relX = Math.max(-1, Math.min(1, (pointer.x - cx) / (rect.width / 2 + PROXIMITY)));
      const relY = Math.max(-1, Math.min(1, (pointer.y - cy) / (rect.height / 2 + PROXIMITY)));

      const target = { ry: relX * MAX_TILT * prox, rx: -relY * MAX_TILT * prox, lift: -MAX_LIFT * prox, glow: prox };
      state.rx += (target.rx - state.rx) * LERP;
      state.ry += (target.ry - state.ry) * LERP;
      state.lift += (target.lift - state.lift) * LERP;
      state.glow += (target.glow - state.glow) * LERP;

      const settled =
        prox === 0 &&
        Math.abs(state.rx) < SETTLED &&
        Math.abs(state.ry) < SETTLED &&
        Math.abs(state.lift) < SETTLED &&
        state.glow < SETTLED;

      if (settled) {
        reset();
        raf = 0;
        return;
      }

      el.style.transform = `perspective(700px) translateY(${state.lift.toFixed(2)}px) rotateX(${state.rx.toFixed(3)}deg) rotateY(${state.ry.toFixed(3)}deg)`;
      el.style.setProperty("--card-glow", state.glow.toFixed(3));
      raf = requestAnimationFrame(step);
    };

    const onMove = (e: PointerEvent) => {
      if (e.pointerType === "touch") return;
      pointer.x = e.clientX;
      pointer.y = e.clientY;
      if (!raf) raf = requestAnimationFrame(step);
    };

    const fine = window.matchMedia("(hover: hover) and (pointer: fine)");
    const reduce = window.matchMedia("(prefers-reduced-motion: reduce)");

    const sync = () => {
      const allowed = cursorMotionAllowed();
      if (allowed && !attached) {
        document.addEventListener("pointermove", onMove, { passive: true });
        attached = true;
      } else if (!allowed && attached) {
        document.removeEventListener("pointermove", onMove);
        attached = false;
        if (raf) cancelAnimationFrame(raf);
        raf = 0;
        reset();
      }
    };
    sync();
    fine.addEventListener("change", sync);
    reduce.addEventListener("change", sync);

    return () => {
      fine.removeEventListener("change", sync);
      reduce.removeEventListener("change", sync);
      if (attached) document.removeEventListener("pointermove", onMove);
      if (raf) cancelAnimationFrame(raf);
      reset();
    };
  }, []);

  return (
    <div ref={ref} className={fit ? "magnetic-card magnetic-fit" : "magnetic-card"} style={style}>
      {children}
    </div>
  );
}
