import { db } from "./db";
import { DEFAULT_APPEARANCE, normalizeAppearance, type AppearanceSettings } from "./appearance-options";
export * from "./appearance-options";

export function getUserAppearance(userId: number): AppearanceSettings {
  const row = db().prepare(
    "SELECT mode, theme_preset, accent, motion, background FROM user_appearance WHERE user_id = ?"
  ).get(userId) as Partial<AppearanceSettings> | undefined;
  return normalizeAppearance(row);
}

export function saveUserAppearance(userId: number, input: Partial<Record<keyof AppearanceSettings, unknown>>): AppearanceSettings {
  const appearance = normalizeAppearance(input);
  db().prepare(
    `INSERT INTO user_appearance (user_id, mode, theme_preset, accent, motion, background, updated_at)
     VALUES (?, ?, ?, ?, ?, ?, ?)
     ON CONFLICT(user_id) DO UPDATE SET mode = excluded.mode, theme_preset = excluded.theme_preset,
       accent = excluded.accent, motion = excluded.motion, background = excluded.background,
       updated_at = excluded.updated_at`
  ).run(userId, appearance.mode, appearance.theme_preset, appearance.accent, appearance.motion, appearance.background, new Date().toISOString());
  return appearance;
}

export function resetUserAppearance(userId: number): AppearanceSettings {
  db().prepare("DELETE FROM user_appearance WHERE user_id = ?").run(userId);
  return DEFAULT_APPEARANCE;
}

export function appearanceDataAttributes(appearance: AppearanceSettings) {
  return {
    "data-mode": appearance.mode,
    "data-theme": appearance.theme_preset,
    "data-accent": appearance.accent,
    "data-motion": appearance.motion,
    "data-background": appearance.background,
  } as const;
}
