export const APPEARANCE_MODES = ["system", "dark", "light"] as const;
export const APPEARANCE_ACCENTS = ["acid-lime", "amber", "violet", "cyan", "redline", "mono"] as const;
export const APPEARANCE_MOTIONS = ["system", "reduced", "full"] as const;
export const APPEARANCE_BACKGROUNDS = ["clean", "waveform", "equalizer", "loop-field", "grain"] as const;
export const APPEARANCE_PRESETS = ["terminal-nightclub", "permission-amber", "codex-violet", "mono-damage", "light-signal"] as const;

export type AppearanceMode = (typeof APPEARANCE_MODES)[number];
export type AppearanceAccent = (typeof APPEARANCE_ACCENTS)[number];
export type AppearanceMotion = (typeof APPEARANCE_MOTIONS)[number];
export type AppearanceBackground = (typeof APPEARANCE_BACKGROUNDS)[number];
export type AppearancePreset = (typeof APPEARANCE_PRESETS)[number];

export interface AppearanceSettings {
  mode: AppearanceMode;
  theme_preset: AppearancePreset;
  accent: AppearanceAccent;
  motion: AppearanceMotion;
  background: AppearanceBackground;
}

export const PRESET_DEFAULTS: Record<AppearancePreset, AppearanceSettings> = {
  "terminal-nightclub": { mode: "dark", theme_preset: "terminal-nightclub", accent: "acid-lime", motion: "system", background: "waveform" },
  "permission-amber": { mode: "dark", theme_preset: "permission-amber", accent: "amber", motion: "system", background: "equalizer" },
  "codex-violet": { mode: "dark", theme_preset: "codex-violet", accent: "violet", motion: "system", background: "loop-field" },
  "mono-damage": { mode: "dark", theme_preset: "mono-damage", accent: "mono", motion: "reduced", background: "grain" },
  "light-signal": { mode: "light", theme_preset: "light-signal", accent: "cyan", motion: "system", background: "grain" },
};

export const DEFAULT_APPEARANCE: AppearanceSettings = PRESET_DEFAULTS["terminal-nightclub"];

const valid = <T extends readonly string[]>(values: T, value: unknown, fallback: T[number]): T[number] =>
  typeof value === "string" && (values as readonly string[]).includes(value) ? value as T[number] : fallback;

export function normalizeAppearance(input: Partial<Record<keyof AppearanceSettings, unknown>> | null | undefined): AppearanceSettings {
  const preset = valid(APPEARANCE_PRESETS, input?.theme_preset, DEFAULT_APPEARANCE.theme_preset);
  const presetDefaults = PRESET_DEFAULTS[preset];
  return {
    mode: valid(APPEARANCE_MODES, input?.mode, presetDefaults.mode),
    theme_preset: preset,
    accent: valid(APPEARANCE_ACCENTS, input?.accent, presetDefaults.accent),
    motion: valid(APPEARANCE_MOTIONS, input?.motion, presetDefaults.motion),
    background: valid(APPEARANCE_BACKGROUNDS, input?.background, presetDefaults.background),
  };
}
