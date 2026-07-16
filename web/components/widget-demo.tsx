"use client";

import { useEffect, useRef, useState } from "react";

type DemoState = "done" | "paused" | "working" | "stopped";

const TRACKS: Record<Exclude<DemoState, "stopped">, { title: string; sub: string; hue: number; duration: number }> = {
  done: { title: "Loopa Ping", sub: "Done sound · built-in", hue: 145, duration: 132 },
  paused: { title: "Alarm Ping", sub: "Paused sound · your agent is waiting", hue: 5, duration: 96 },
  working: { title: "focus-loop.mp3", sub: "Working sound · folder playlist", hue: 215, duration: 213 },
};

/// A visual mock of the Mac widget: fake waveform cover, fake scrubber, real
/// idea. No audio, no copyrighted anything — the point is to make the product
/// obvious before the download.
export function WidgetDemo() {
  const [state, setState] = useState<DemoState>("done");
  const [position, setPosition] = useState(42);
  const timer = useRef<ReturnType<typeof setInterval> | null>(null);

  const playing = state !== "stopped";
  const track = TRACKS[playing ? state : "done"];

  useEffect(() => {
    if (timer.current) clearInterval(timer.current);
    if (playing) {
      timer.current = setInterval(() => {
        setPosition((p) => (p + 1) % track.duration);
      }, 1000);
    }
    return () => {
      if (timer.current) clearInterval(timer.current);
    };
  }, [playing, track.duration]);

  function trigger(next: Exclude<DemoState, "stopped">) {
    // The Loopa rule: retriggering the same state never restarts the song.
    if (state === next) return;
    setState(next);
    setPosition(next === "paused" ? 0 : 37);
  }

  const clock = (s: number) => `${Math.floor(s / 60)}:${String(s % 60).padStart(2, "0")}`;
  const progress = playing ? (position / track.duration) * 100 : 30;

  return (
    <div className="demo-widget">
      <div className="row" style={{ justifyContent: "space-between", marginBottom: "0.5rem" }}>
        <strong style={{ fontSize: "0.9rem" }}>Loopa</strong>
        <span className="pill" style={playing ? { borderColor: `hsl(${track.hue}, 60%, 55%)`, color: `hsl(${track.hue}, 60%, 65%)` } : undefined}>
          {playing ? (state === "paused" ? "Alarm" : "Playing") : "Ready"}
        </span>
      </div>

      <svg className="demo-cover" viewBox="0 0 200 200" role="img" aria-label={`${track.title} cover art`}>
          <defs>
            <linearGradient id="demo-cover-gradient" x1="0" y1="0" x2="1" y2="1">
              <stop offset="0" stopColor={`hsl(${track.hue}, 35%, 20%)`} />
              <stop offset="1" stopColor="var(--color-surface-0)" />
            </linearGradient>
          </defs>
          <rect width="200" height="200" fill="url(#demo-cover-gradient)" />
          {[38, 62, 30, 55, 44].map((height, i) => (
            <rect
              key={i}
              x={28 + i * 30}
              y={158 - (playing ? height : height * 0.35)}
              width={15}
              height={playing ? height : height * 0.5}
              rx={5}
              fill={`hsl(${track.hue}, 55%, ${40 + i * 5}%)`}
              style={{ transition: "all var(--motion-duration-med) var(--motion-ease)" }}
            />
          ))}
      </svg>
      <div className="demo-metadata">
          <div style={{ fontWeight: 600, fontSize: "1rem" }}>{playing ? track.title : "Stopped"}</div>
          <div className="muted" style={{ fontSize: "0.75rem" }}>
            {playing ? track.sub : "Resume position saved. Obviously."}
          </div>
      </div>

      <div className="row" style={{ margin: "0.6rem 0", gap: "0.5rem" }}>
        <span className="faint small" style={{ fontVariantNumeric: "tabular-nums" }}>{clock(playing ? position : 42)}</span>
        <div className="demo-scrubber">
          <div className="demo-scrubber-fill" style={{ width: `${progress}%`, background: `hsl(${track.hue}, 55%, 55%)` }} />
        </div>
        <span className="faint small" style={{ fontVariantNumeric: "tabular-nums" }}>{clock(track.duration)}</span>
      </div>

      <div className="row" style={{ justifyContent: "center", marginBottom: "0.85rem" }}>
        <button
          type="button"
          className="demo-play"
          aria-label={playing ? "Pause demo" : "Resume demo"}
          onClick={() => setState(playing ? "stopped" : "done")}
          style={{ background: `hsl(${track.hue}, 60%, 55%)` }}
        >
          {playing ? "Ⅱ" : "▶"}
        </button>
      </div>

      <button type="button" className="secondary" onClick={() => setState("stopped")} disabled={!playing} style={{ width: "100%" }}>
        ■&ensp; Stop Music
      </button>

      <div className="row" style={{ gap: "0.35rem", flexWrap: "wrap", marginTop: "0.75rem" }}>
        <button type="button" className="secondary" onClick={() => trigger("done")}>
          Done
        </button>
        <button type="button" className="secondary" onClick={() => trigger("paused")}>
          Paused
        </button>
        <button type="button" className="secondary" onClick={() => trigger("working")}>
          Working
        </button>
      </div>
      <div className="row" style={{ gap: "0.3rem", marginTop: "0.6rem" }}>
        {["Claude Code", "Codex", "Gemini CLI"].map((tool) => (
          <span key={tool} className="pill" style={{ fontSize: "0.68rem" }}>
            {tool} ✓
          </span>
        ))}
      </div>
      <p className="demo-hover-detail">
        Soundboard — Done: {TRACKS.done.title} · Paused: {TRACKS.paused.title} · Working: {TRACKS.working.title}.
        Missing file? Falls back to Loopa Ping.
      </p>
      <p className="faint small" style={{ margin: "0.5rem 0 0" }}>
        Demo. The real widget plays actual sound — yours, or Spotify&apos;s, looping until you stop it.
      </p>
    </div>
  );
}
