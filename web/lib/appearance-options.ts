export const APPEARANCE_MODES = ["system", "dark", "light"] as const;
export const APPEARANCE_ACCENTS = ["amber", "acid-lime", "violet", "cyan", "redline", "mono"] as const;
export const APPEARANCE_MOTIONS = ["system", "reduced", "full"] as const;
export const APPEARANCE_BACKGROUNDS = ["clean", "loop-field", "grain"] as const;
export const APPEARANCE_PRESETS = ["permission-amber", "terminal-nightclub", "codex-violet", "mono-damage", "light-signal"] as const;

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
  "terminal-nightclub": { mode: "dark", theme_preset: "terminal-nightclub", accent: "acid-lime", motion: "system", background: "clean" },
  "permission-amber": { mode: "system", theme_preset: "permission-amber", accent: "amber", motion: "system", background: "clean" },
  "codex-violet": { mode: "dark", theme_preset: "codex-violet", accent: "violet", motion: "system", background: "loop-field" },
  "mono-damage": { mode: "dark", theme_preset: "mono-damage", accent: "mono", motion: "reduced", background: "grain" },
  "light-signal": { mode: "light", theme_preset: "light-signal", accent: "cyan", motion: "system", background: "grain" },
};

// The house default: system mode, neutral surfaces, ember-orange signal.
export const DEFAULT_APPEARANCE: AppearanceSettings = PRESET_DEFAULTS["permission-amber"];

const valid = <T extends readonly string[]>(values: T, value: unknown, fallback: T[number]): T[number] =>
  typeof value === "string" && (values as readonly string[]).includes(value) ? value as T[number] : fallback;

// Missing or invalid values normalize to the house default: orange accent,
// system mode. Valid stored choices always pass through untouched.
export function normalizeAppearance(input: Partial<Record<keyof AppearanceSettings, unknown>> | null | undefined): AppearanceSettings {
  return {
    mode: valid(APPEARANCE_MODES, input?.mode, DEFAULT_APPEARANCE.mode),
    theme_preset: valid(APPEARANCE_PRESETS, input?.theme_preset, DEFAULT_APPEARANCE.theme_preset),
    accent: valid(APPEARANCE_ACCENTS, input?.accent, DEFAULT_APPEARANCE.accent),
    motion: valid(APPEARANCE_MOTIONS, input?.motion, DEFAULT_APPEARANCE.motion),
    background: valid(APPEARANCE_BACKGROUNDS, input?.background, DEFAULT_APPEARANCE.background),
  };
}
