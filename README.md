# Loopa 🎶

> **reverse Strava for engineers**

Loopa is a native Mac menu-bar companion for AI coding agents. When Claude Code, Codex, Gemini CLI, or Grok finishes a run, it pokes Loopa. Loopa plays your victory sound, loops it until *you* turn it off, and tallies what actually happened: tickets completed, loops endured, victory-noise time — and, separately, how long you left an agent hanging on a permission prompt versus how long you ignored a finished run.

The joke, and the feature: if an agent finishes another ticket while the music is already playing, the song does **not** restart. It keeps going, and Loopa counts another ticket. Strava measures your effort. Loopa measures how long the machines have been doing your job.

Optionally, sign into the Loopa website for a dashboard, a profile with a bio, friends, an activity feed, and several goofy leaderboards. The app is fully usable without an account — signed out, nothing ever leaves your machine.

## Requirements

- macOS 13 or later (Apple Silicon or Intel)
- Xcode Command Line Tools (Swift 5.9+): `xcode-select --install`
- For the optional website: Node.js 24+ (uses the built-in `node:sqlite` — no other services)

## Install & run the Mac app

```sh
git clone <this repo> loopa && cd loopa
swift build -c release
.build/release/loopa            # launches the menu-bar app (music note icon)
```

Optionally put the CLI on your PATH:

```sh
ln -s "$(pwd)/.build/release/loopa" /usr/local/bin/loopa
```

Or build a double-clickable app bundle (menu-bar only, no Dock icon): `./scripts/build-app.sh && open dist/Loopa.app`. There's no hosted .dmg yet — the repo is private and the app isn't signed/notarized; the website's Download page says exactly that instead of pretending.

## Sound

**Loopa works immediately.** First launch uses **Loopa Ping**, a short built-in chime synthesized on first use (the repo ships zero audio assets — nothing to license, and no, the default is not "Never Gonna Give You Up"; a rickroll preset only ever makes sense later, legally, through a connected music provider).

The popover shows the current sound music-player-style: cover art (embedded album art from MP3/M4A metadata when present, a clean placeholder otherwise — files without art are normal, not an error), plus a scrubber with position and duration. The scrubber is draggable to seek; the saved resume position lines up with it.

Sound sources:

| Source | Status |
|---|---|
| Loopa Ping (built-in) | ✅ default |
| Local file | ✅ |
| Local folder playlist | ✅ new in v0.3 |
| Apple Music | ⏳ coming soon (needs a signed bundle + MusicKit entitlement — not faked) |
| Spotify | 🔮 future |

**Folder playlists:** pick a folder and choose what happens when a track ends — **Repeat one**, **In order** (alphabetical, wraps around), or **Shuffle** (random different track). The **"New track per ticket"** checkbox picks a fresh track on each trigger instead of resuming the last one; leave it off and shuffle only rotates when a song finishes, which in practice means roughly one song per work session.

Apple Music and Spotify are music providers, not sign-in methods — account identity (the website) and music sources (the app) stay separate.

## Playback modes

| Mode | Behavior | Works with |
|---|---|---|
| **Completion** | Silent while the agent works; play when it finishes; loop until you stop it. Classic Loopa. | every connected tool |
| **Reverse** | Play *while* the agent works — a "still running" indicator. Stops on completion. | Claude Code only (needs the work-start signal) |
| **Permission alarm** | Quiet during normal work; rings when the agent is waiting on a permission prompt; stops when you respond. | Claude Code only (needs the Notification hook) |

The mode picker is in the popover (or `loopa mode <completion|reverse|permissionAlarm>`). The UI states plainly which tools each mode works with — Codex/Gemini/Grok only report completions today, so reverse and alarm can't pretend to work there.

## Idle stats: permission idle vs post-ticket idle

Loopa tracks two kinds of wasted time, separately:

- **Permission idle** — the agent asked for permission and sat waiting. Measured from Claude's Notification hook until the next signal from that agent (your next prompt, or the run finishing). It's an estimate, capped at 4h per window.
- **Post-ticket idle** — the agent finished and *you* didn't notice. Measured from a completion until you stop the music or send the next prompt.

Both show in the popover, `loopa status`, and (if you sync) the dashboard. If you rack up a lot of permission idle in trusted workspaces, the dashboard suggests reviewing per-project permission settings — deliberately, never "just grant everything".

## CLI

```sh
loopa trigger [--event E] [--source S] [--type T]   # report an agent signal
loopa stop | status | volume 40 | mode reverse
loopa install-hook --tool claude|codex               # install hooks (backs up config first)
loopa uninstall-hook --tool claude|codex             # remove only Loopa's hooks (with backup)
loopa copy-hook --tool claude|codex|gemini|grok      # print + copy the setup snippet
loopa test-hook --tool <tool>                        # fire a test trigger (never edits config)
loopa signin --server URL --token TOKEN | signout | sync
```

Event types: `completion` (default), `work_start`, `permission_wait_start`, `permission_wait_end`, `work_end`. Sources: `claude`, `codex`, `gemini`, `grok`, `manual`. Bare `loopa trigger --event Stop` (the v0.1 hook command) still counts as a claude completion.

If the app isn't running, nothing silently fails: completions queue as pending (counted next launch), other signals are recorded without invented idle timings, and `status`/`volume`/`mode`/`signin`/`sync` work against on-disk state.

## Connecting your coding tools

Popover → **Coding tools**. Each card shows a genuinely detected status (Connected / Not connected / Stale path / Manual setup / Experimental / Invalid config) with Install/Update, Test, Copy snippet, and Remove where applicable. Test never touches config. Every automatic edit makes a timestamped backup and preserves unrelated settings.

- **Claude Code** — Install merges **three** hooks into `~/.claude/settings.json`: `Stop` (completion), `Notification` (permission waits), `UserPromptSubmit` (work start). That's what powers all three playback modes and both idle stats. Verify with `/hooks` inside Claude Code. Idempotent; upgrades v0.1/v0.2 installs in place; refuses invalid JSON; Remove strips only Loopa's entries from every hook key.
- **Codex** — one `notify` line at the top of `~/.codex/config.toml` (completion signal only). An existing non-Loopa notify command is never overwritten.
- **Gemini CLI / Grok** — honest shell wrappers (the sound fires when a run ends); Grok is marked experimental. Detection scans your shell profile — the card only says Connected when the wrapper is really there.

## Website: dashboard, friends, leaderboards

```sh
cd web && npm install && npm run dev   # http://localhost:3000
```

- **/dashboard** — the heart of the logged-in experience: today's tickets, permission idle, post-ticket idle, top tool; all-time stats; usage cards (top model says "Unknown" and API-equivalent cost says "unavailable" until real model/token data exists — Loopa doesn't guess); recent activity; your rank.
- **/leaderboard** — categories grouped as **Productive** (tickets, streak, fastest permission response), **Chaotic** (loops endured, victory noise, post-ticket idle — labeled as the wall of shame, not productivity), and **By tool** (Claude/Codex/Gemini/Grok), plus a friends board. Default ranking is tickets with streak as tiebreaker; victory noise never ranks the main board.
- **/profile/[username]** — display name, bio, joined date, stats, recent public activity.
- **/friends** — friend requests (send/accept/decline), friends list, friends leaderboard.
- **/activity** — summarized feed ("@malachi completed 8 tickets", "waited 2m 14s across 1 permission prompt", "is on a 2-day streak"). Never project names, paths, prompts, or code.
- **/settings** — profile (display name, bio, visibility: public / friends-only / private), app token (view + regenerate), and plain-language notes on what's controlled app-side.
- **/download**, **/privacy**, **/terms**.

Auth is still dev-mode (username = account, documented on the login page); the UI is shaped for Google/Apple sign-in later. Storage is SQLite via `node:sqlite` at `web/data/loopa.db` (gitignored); v0.2 databases migrate in place.

### Sync semantics

Opt-in by signing in; auto-syncs after each event plus a manual **Sync now**. Offline events queue locally (capped at 500). Idempotent end to end: event UUIDs dedupe server-side, lifetime counters MAX-merge, and re-syncing can never double-count. The server drops malformed events and future timestamps, and caps 500 events per request. No serious anti-cheat — padding your ticket count only devalues your own victory noise.

## Privacy

**Loopa never uploads your code, prompts, model outputs, repository contents, raw local file paths, or selected audio files.** The sync payload per event is exactly: `event_id`, `source`, `event_name`, `event_type`, `occurred_at`, and optional `idle_category`/`idle_seconds`/`duration_seconds`/`model_name`/`project_alias` — plus five lifetime counters. The server database has no columns where anything else could land. Signed out, the app makes zero network requests. Full text lives at `/privacy` on the website.

Local state: `~/Library/Application Support/Loopa/` (`state.json`, `events.json`, `events.log`, the generated `loopa-ping.wav`, and the CLI socket).

## Manual test flow

1. Launch Loopa; confirm **Loopa Ping** with placeholder cover and a `–:––`→`2:12`-style scrubber.
2. `loopa trigger --event Stop --source claude` — ping starts looping; scrubber moves.
3. Trigger again while playing — no restart; ticket count increments.
4. Stop from the popover; trigger again — resumes from the saved position (matching the scrubber).
5. Pick a folder playlist; confirm tracks advance per the selected mode and cover art appears where files have it.
6. `loopa mode reverse`, then `--type work_start` (music on) and a completion (music off).
7. `loopa mode permissionAlarm`, then `--type permission_wait_start` (alarm) and `--type work_start` (silence); check `loopa status` shows permission idle and post-ticket idle separately.
8. Test all four tool cards; run the web app; sign in; sync; confirm dashboard/profile/leaderboard update; sync again and confirm `0 new`.

## Current limitations

- Reverse and permission-alarm modes are Claude Code-only — other tools don't emit start/permission signals Loopa can honestly consume.
- Permission idle is an estimate (measured to the next agent signal), and idle windows die with the app if it's quit mid-wait (recorded at quit, not invented later).
- Model names and token counts aren't collected yet, so the usage cards say Unknown/unavailable rather than guessing.
- Website auth is dev-mode; account deletion isn't self-serve (stated in the privacy policy).
- Loop counting restarts the file each pass — a barely-perceptible gap at the loop point.
- Streaks and "today" are UTC.

## Future ideas

- **Spotify / Apple Music** as real music providers (the provider model and the settings UI are already shaped for them).
- Google/Apple sign-in for the website.
- Signed/notarized app bundle, hosted .dmg, in-app update check.
- Model/token-aware usage stats and a real (still clearly approximate) cost estimate.
- Per-tool playback-mode overrides; sound packs; project aliases; team leaderboards.
- Plan flags exist conceptually (free local app forever; paid tiers would only ever gate cloud features) — no payments code exists and none is planned for v0.3.
