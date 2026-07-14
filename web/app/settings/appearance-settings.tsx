"use client";

import { useEffect, useRef, useState } from "react";
import { useRouter } from "next/navigation";
import {
  APPEARANCE_ACCENTS,
  APPEARANCE_BACKGROUNDS,
  APPEARANCE_MODES,
  APPEARANCE_MOTIONS,
  APPEARANCE_PRESETS,
  DEFAULT_APPEARANCE,
  PRESET_DEFAULTS,
  type AppearanceSettings,
} from "../../lib/appearance-options";

const LABELS = {
  mode: { system: "System", dark: "Dark", light: "Light" },
  accent: { "acid-lime": "Acid Lime", amber: "Amber", violet: "Violet", cyan: "Cyan", redline: "Redline", mono: "Mono" },
  motion: { system: "System", reduced: "Reduced", full: "Full" },
  background: { clean: "Clean", waveform: "Waveform", equalizer: "Equalizer", "loop-field": "Loop Field", grain: "Grain" },
  preset: { "terminal-nightclub": "Terminal Nightclub", "permission-amber": "Permission Amber", "codex-violet": "Codex Violet", "mono-damage": "Mono Damage", "light-signal": "Light Signal" },
} as const;

const PRESET_COPY: Record<(typeof APPEARANCE_PRESETS)[number], string> = {
  "terminal-nightclub": "Graphite, acid signal, late-night utility.",
  "permission-amber": "Warm warning energy for permission-heavy nights.",
  "codex-violet": "Cool synthetic surfaces with an active-agent pulse.",
  "mono-damage": "Brutalist chart printout. Almost no color.",
  "light-signal": "Warm paper, graphite ink, clean signal color.",
};

function applyAppearance(value: AppearanceSettings) {
  const root = document.documentElement;
  root.dataset.mode = value.mode;
  root.dataset.theme = value.theme_preset;
  root.dataset.accent = value.accent;
  root.dataset.motion = value.motion;
  root.dataset.background = value.background;
}

export function AppearanceSettingsForm({ initial }: { initial: AppearanceSettings }) {
  const router = useRouter();
  const [appearance, setAppearance] = useState(initial);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<string | null>(null);
  const saved = useRef(initial);
  const dirty = JSON.stringify(appearance) !== JSON.stringify(saved.current);

  useEffect(() => {
    applyAppearance(appearance);
  }, [appearance]);

  useEffect(() => () => applyAppearance(saved.current), []);

  async function persist(action: "save" | "reset") {
    setBusy(true);
    setMessage(null);
    try {
      const response = await fetch("/api/appearance", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(action === "reset" ? { action: "reset" } : appearance),
      });
      const body = await response.json();
      if (!response.ok) throw new Error(body.error ?? "Could not save appearance.");
      saved.current = body.appearance;
      setAppearance(body.appearance);
      setMessage(action === "reset" ? "Back to Terminal Nightclub." : "Appearance saved.");
      router.refresh();
    } catch (caught) {
      setMessage(caught instanceof Error ? caught.message : "Could not save appearance.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="appearance-settings">
      <fieldset className="appearance-fieldset">
        <legend>Theme preset</legend>
        <div className="preset-grid">
          {APPEARANCE_PRESETS.map((preset) => (
            <label className="preset-option" key={preset}>
              <input type="radio" name="appearance-preset" value={preset} checked={appearance.theme_preset === preset} onChange={() => setAppearance(PRESET_DEFAULTS[preset])} />
              <span className={`preset-swatch preset-${preset}`} aria-hidden="true"><i /><i /><i /></span>
              <span><strong>{LABELS.preset[preset]}</strong><small>{PRESET_COPY[preset]}</small></span>
            </label>
          ))}
        </div>
      </fieldset>

      <div className="appearance-control-grid">
        <ChoiceField label="Mode" hint="Use system appearance, or pin the site to dark or light.">
          {APPEARANCE_MODES.map((mode) => <Choice key={mode} name="appearance-mode" label={LABELS.mode[mode]} checked={appearance.mode === mode} onChange={() => setAppearance({ ...appearance, mode })} />)}
        </ChoiceField>
        <ChoiceField label="Motion" hint="System respects your operating-system reduced-motion preference.">
          {APPEARANCE_MOTIONS.map((motion) => <Choice key={motion} name="appearance-motion" label={LABELS.motion[motion]} checked={appearance.motion === motion} onChange={() => setAppearance({ ...appearance, motion })} />)}
        </ChoiceField>
      </div>

      <fieldset className="appearance-fieldset">
        <legend>Accent</legend>
        <p className="faint small">Brand highlights change. Done, Paused, and Working keep their semantic signal colors.</p>
        <div className="accent-grid">
          {APPEARANCE_ACCENTS.map((accent) => (
            <label className="accent-option" key={accent}>
              <input type="radio" name="appearance-accent" value={accent} checked={appearance.accent === accent} onChange={() => setAppearance({ ...appearance, accent })} />
              <span className={`accent-dot accent-${accent}`} aria-hidden="true" />
              <span>{LABELS.accent[accent]}</span>
            </label>
          ))}
        </div>
      </fieldset>

      <fieldset className="appearance-fieldset">
        <legend>Background</legend>
        <div className="choice-row background-choices">
          {APPEARANCE_BACKGROUNDS.map((background) => <Choice key={background} name="appearance-background" label={LABELS.background[background]} checked={appearance.background === background} onChange={() => setAppearance({ ...appearance, background })} />)}
        </div>
      </fieldset>

      <AppearancePreview />

      <div className="appearance-actions">
        <button type="button" disabled={busy || !dirty} onClick={() => persist("save")}>{busy ? "Saving…" : "Save appearance"}</button>
        <button type="button" className="secondary" disabled={busy || JSON.stringify(appearance) === JSON.stringify(DEFAULT_APPEARANCE)} onClick={() => persist("reset")}>Reset to default</button>
        {dirty && !busy && <span className="faint small">Previewing unsaved changes.</span>}
        {message && <span className={message.includes("Could not") ? "error" : "ok"} role="status">{message}</span>}
      </div>
    </div>
  );
}

function ChoiceField({ label, hint, children }: { label: string; hint: string; children: React.ReactNode }) {
  return <fieldset className="appearance-fieldset"><legend>{label}</legend><p className="faint small">{hint}</p><div className="choice-row">{children}</div></fieldset>;
}

function Choice({ name, label, checked, onChange }: { name: string; label: string; checked: boolean; onChange: () => void }) {
  return <label className="choice-option"><input type="radio" name={name} checked={checked} onChange={onChange} /><span>{label}</span></label>;
}

function AppearancePreview() {
  return (
    <section className="appearance-preview" aria-label="Appearance preview">
      <div className="appearance-preview-heading"><div><span className="loopa-label">Live preview</span><strong>Agent finished. Damage documented.</strong></div><span className="pill tone-accent">Now playing</span></div>
      <div className="appearance-preview-grid">
        <div className="preview-player">
          <div className="preview-cover"><span>LP</span><i /><i /><i /></div>
          <div><strong>Victory Noise</strong><small>Loopa Signal Department</small><div className="preview-progress"><span /></div></div>
        </div>
        <div className="preview-states"><span className="preview-state done">Done</span><span className="preview-state paused">Paused</span><span className="preview-state working">Working</span></div>
        <div className="preview-ranking"><span>#3</span><span className="preview-avatar">P</span><span><strong>@piggopie</strong><small>Permission Goblin</small></span><b>42 loops</b></div>
        <div className="preview-action"><button type="button" disabled>Sample signal</button><small>Preview only</small></div>
      </div>
    </section>
  );
}
