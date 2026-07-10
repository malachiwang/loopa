# Loopa 🎶 — v0.4

> **reverse Strava for engineers**

Loopa is a native Mac menu-bar companion for AI coding agents. When Claude Code, Codex, Gemini CLI, or Grok finishes a run, it pokes Loopa. Loopa plays your victory sound, loops it until *you* turn it off, and tallies what actually happened: tickets completed, loops endured, victory noise — and, separately, how long you left an agent hanging on a permission prompt versus how long you ignored a finished run.

The joke, and the feature: if an agent finishes another ticket while the music is already playing, the song does **not** restart. It keeps going, and Loopa counts another ticket.

The optional website adds the social layer: a dashboard, profiles with bios, friends, activity, weekly recaps, badges, archetypes, deliberately unserious engineer ratings, and several categories of leaderboard. The app is fully usable without an account — signed out, nothing ever leaves your machine.

## Requirements

- macOS 13+ (Apple Silicon or Intel), Xcode Command Line Tools (`xcode-select --install`)
- Website (optional): Node.js 24+ (built-in `node:sqlite`; no other services)

## Build & run (developers)

```sh
git clone <this repo> loopa && cd loopa
swift build -c release
.build/release/loopa              # menu-bar app (music note icon)
ln -s "$(pwd)/.build/release/loopa" /usr/local/bin/loopa   # optional CLI on PATH
```

### Package a DMG

```sh
./scripts/build-app.sh            # dist/Loopa.app (menu-bar only, no Dock icon)
./scripts/package-dmg.sh          # dist/Loopa-<VERSION>.dmg via hdiutil
./scripts/package-dmg.sh --publish  # also copies it to web/public/downloads/,
                                    # which makes the website's download button live
```

The version comes from the `VERSION` file (single source: DMG name, app bundle `CFBundleShortVersionString`, and `loopa version`). Without `CODESIGN_IDENTITY` set, builds are ad-hoc signed and the script says so — Gatekeeper will prompt once on first open. Signing/notarization, a hosted DMG with version history, and an in-app update check are the planned distribution path.

The website's homepage owns the user-facing download story: if a DMG exists under `web/public/downloads/` the button links to it; otherwise it's visibly disabled. Build-from-source instructions live here in the README only — the public site never tells users to clone anything.

## Sound & playback

First launch uses **Loopa Ping**, a synthesized built-in chime (zero audio assets shipped, nothing to license). The popover is music-player-shaped: cover art (embedded album art when a file has it, clean placeholder otherwise), a draggable scrubber with position/duration, and a resume position that survives stops and restarts.

Sources: built-in ping · local file · **folder playlist** (repeat one / in order / shuffle, plus "new track per ticket"). Apple Music shows as *coming soon* (MusicKit needs a signed, entitlement-provisioned bundle — not faked), Spotify as *future*. Music providers are never a sign-in method.

**Playback modes:** Completion (classic — silent while agents work, loop when done) works with every tool. Reverse (music *while* the agent works) and Permission alarm (rings only while an agent waits on a prompt) are Claude Code-only, because only Claude emits the needed signals; the UI says so plainly.

**Session ritual:** set an optional ticket goal (popover footer, or `loopa goal 5`). The stats box shows progress; hitting the goal sends one dry notification. Reset session clears it.

## Idle stats

Two kinds of wasted time, tracked separately, both estimates (capped 4h/window, measured to the next agent signal):

- **Permission idle** — the agent asked, you were elsewhere.
- **Post-ticket idle** — the agent finished, you didn't notice.

## CLI

```sh
loopa trigger [--event E] [--source S] [--type T]   # report an agent signal
loopa stop | status | volume 40 | mode reverse | goal 5
loopa install-hook / uninstall-hook --tool claude|codex   # with timestamped backups
loopa copy-hook / test-hook --tool claude|codex|gemini|grok
loopa signin --server URL --token TOKEN | signout | sync
```

Types: `completion` (default), `work_start`, `permission_wait_start`, `permission_wait_end`, `work_end`. Bare `loopa trigger --event Stop` (the v0.1 hook command) still counts as a claude completion. Hook setup per tool is unchanged from v0.3 (popover → Coding tools; Claude installs Stop + Notification + UserPromptSubmit; Codex gets a `notify` line; Gemini/Grok are honest shell wrappers with real detection).

## Website

```sh
cd web && npm install && npm run dev   # http://localhost:3000
```

**Accounts (dev mode):** username + password, scrypt-hashed, stored in the local SQLite database (`web/data/loopa.db`, gitignored). `/login` has normal Sign in / Create account panels; creating an account lands on the dashboard. Accounts created before v0.4 have no password — they sign in with their access token ("Use access token instead" on the login page), then set a password in Settings. Google/Apple sign-in is the plan for a hosted deployment.

**The personality layer** (all computed from stats Loopa already has; nothing invented):

- **Engineer ratings** — letter grades (S–D, or "?" when data is missing) for Completion Rate, Permission Reflex, Loop Endurance, Idle Goblin Risk, Tool Diversity, and more, plus a level and a 0–100 Chaos Index. Formulas are a few lines each, documented in `web/lib/personality.ts`, and chosen by vibes. Every rating view carries the disclaimer: fake-serious, not for hiring/firing/managers. Automation Trust and Review Discipline show "?" because Loopa genuinely can't detect them.
- **Archetypes** — Permission Goblin, Loop Monk, Silent Assassin, Night Shift Gremlin, The Human Bottleneck, Agent Polyglot, Chaos Engineer, Agent Wrangler… first matching rule wins; under 3 tickets you're an Uncalibrated Gremlin. "Night" is a UTC window (~2 AM in US timezones) — approximate on purpose.
- **Badges** — 12 derived achievements (First Loop, Loop Prisoner, Actually Working, Touch Grass, Reflex Arc, Social Looper…). Awarding is idempotent (`UNIQUE(user_id, badge_key)`); unlocks appear in the activity feed if your badges are public. The Rickroll Incident and False Productivity are deliberately absent — the data they'd need (track identity, agent runtime) doesn't sync, so they can't be awarded honestly.
- **Profile cards** — the shareable stat card on your profile, dashboard, and `/profile/<username>/card`, with a copy-link button. Respects visibility.
- **Weekly recap** (`/recap`) — completions, victory noise (from playback events), permission/post-ticket idle, top tool, most chaotic day, new badges, archetype. Good empty state when the week was quiet.
- **Friend comparisons** — the Friends page adds "you vs your circle this week" with dry callouts (ticket gaps, fastest permission reflex, the circle's current Loop Monk).
- **Leaderboards** — Productive (tickets/streak/permission reflex), Chaotic (loops, noise, post-ticket idle a.k.a. the wall of shame, weekly chaos), Identity (level, Chaos Index, badge count), By tool, and Friends. The main board still ranks by tickets — never victory noise.

**Settings** control all of it: profile visibility (public/friends/private) as the outer gate, plus per-feature toggles (ratings, badges, tool breakdown, usage/cost — off by default, leaderboards overall, chaos boards separately), password management, and the app token (view/regenerate).

Internal plan flags exist (`users.plan`, everyone `'full'`) so future Free/Pro/Teams tiers have somewhere to land; nothing checks them and there are no payments, paywalls, or upgrade buttons.

## Privacy

**Loopa never uploads code, prompts, model outputs, repository contents, raw local file paths, or selected audio files.** Per event, sync sends exactly: `event_id`, `source`, `event_name`, `event_type`, `occurred_at`, and optional `idle_category` / `idle_seconds` / `duration_seconds` / `model_name` / `project_alias` — plus five lifetime counters. The server schema has no columns where anything else could land. Signed out, zero network requests. Ratings/archetypes/badges are computed from those numbers and follow your visibility settings. Full text: `/privacy` (and `/terms` for the "don't use joke grades in performance reviews" clause).

## Manual test flow

1. Launch Loopa; trigger; confirm ping loops, scrubber moves, repeated triggers don't restart, stop/resume works.
2. `loopa goal 2`, trigger twice, get the one dry notification.
3. `./scripts/package-dmg.sh --publish`, run the website, confirm the homepage download button serves the DMG.
4. Create an account at `/login`, land on `/dashboard`, see ratings/archetype/badges appear as data arrives.
5. Sync (`loopa signin` + `loopa sync`), re-sync, confirm `0 new` and no badge re-awards.
6. Add a friend, check the weekly comparison, flip visibility toggles and watch boards/profiles respect them.

## Current limitations

- Reverse/permission-alarm modes are Claude Code-only; model names and token counts aren't collected (usage cards say Unknown/unavailable).
- Night-related badges/archetypes use UTC windows — approximately 2 AM in US timezones, exactly 2 AM in Greenwich.
- Weekly victory noise comes from playback events, so pre-v0.4 noise only exists in lifetime totals.
- Dev-mode auth; no account deletion self-serve yet (stated in the privacy policy).
- DMGs are unsigned dev builds until signing credentials exist.

## Future ideas

Spotify/Apple Music as real providers · Google/Apple sign-in · signed/notarized hosted DMG + update check · model/token-aware usage and honest cost estimates · per-tool mode overrides · sound packs · project aliases · team leaderboards · image export for profile cards.
