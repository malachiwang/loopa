# Loopa 🎶

> **reverse Strava for engineers**

Loopa is a tiny Mac menu-bar companion for AI coding agents. When Claude Code, Codex, Gemini CLI, or Grok finishes a run, it pokes Loopa. Loopa plays your victory sound, loops it until *you* turn it off, and tallies the session: tickets completed, song loops finished, total victory-noise time — with a per-tool breakdown.

The joke, and the feature: if an agent finishes another ticket while the music is already playing, the song does **not** restart. It keeps going, and Loopa counts another ticket. Strava measures your effort. Loopa measures how long the machines have been doing your job.

Optionally, sign into the Loopa website and your completion stats land on goofy public leaderboards. The app is fully usable without an account — signed out, nothing ever leaves your machine.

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

Or build a double-clickable app bundle (menu-bar only, no Dock icon):

```sh
./scripts/build-app.sh          # produces dist/Loopa.app
open dist/Loopa.app
```

The same binary is both the app and the CLI: no arguments launches the menu-bar app; a subcommand talks to it.

## Sound

**Loopa works immediately.** First launch uses **Loopa Ping**, a short built-in victory chime (synthesized on first use — the repo ships zero audio files, so there's nothing to license). It loops, obeys the volume slider, stops/resumes, and counts stats like any other sound.

To use your own music: popover → **Change sound** → **Custom local file…** and pick any local audio file (mp3, m4a, wav, aiff — anything AVFoundation reads). Switching back to the built-in ping is one click. A local file selected in v0.1 survives the upgrade untouched.

Sound sources are a small provider model:

| Source | Status |
|---|---|
| Loopa Ping (built-in) | ✅ default |
| Custom local file | ✅ works as in v0.1 |
| Apple Music | ⏳ coming soon — see below |
| Spotify | 🔮 future — see below |

**Apple Music** is the natural first streaming integration for a Mac-first app, but MusicKit playback requires a signed app bundle with an entitlement provisioned through an Apple Developer account — not something a `swift build` binary can honestly do. Rather than fake it, v0.2 shows it as disabled "coming soon". **Spotify** stays future work on purpose: OAuth + Premium + API friction shouldn't gate a victory chime. Neither option pretends to work. (And no, "Never Gonna Give You Up" is not the shipped default sound — a rickroll preset only makes sense later, legally, through a connected music provider.)

## CLI

```sh
loopa trigger [--event E] [--source S]  # count a completion; start/continue the sound
loopa stop                              # stop playback (saves resume position)
loopa status                            # stats, source breakdown, hook + sync status
loopa volume 40                         # set volume (0–100)
loopa install-hook --tool claude|codex  # install a hook (backs up config first)
loopa uninstall-hook --tool claude|codex# remove only Loopa's hook (with backup)
loopa copy-hook --tool <tool>           # print + copy the setup snippet
loopa test-hook --tool <tool>           # fire a test trigger (never edits config)
loopa signin --server URL --token TOKEN # connect a website account
loopa signout                           # disconnect (local app keeps working)
loopa sync                              # push unsynced completion events
```

Sources: `claude`, `codex`, `gemini`, `grok`, `manual` (anything else counts as `unknown`).

**Backward compatibility:** bare `loopa trigger --event Stop` — the exact command v0.1 installed into Claude hooks — still works and counts as `claude`. Any other event without `--source` counts as `manual`.

If the app isn't running, commands don't silently fail: `trigger` queues the completion as pending (counted, with its source, next time Loopa opens), `status` reads from disk, `volume`/`signin`/`sync` work directly against the saved state.

## Connecting your coding tools

Open the popover → **Coding tools**. Each tool card shows a real detected status (Connected / Not connected / Stale path / Manual setup / Experimental / Invalid config), plus Install/Update, Test, Copy snippet, and Remove where applicable. **Test** fires a local trigger with that tool's source and never touches config. Every automatic config edit makes a timestamped backup first and never touches unrelated settings.

### Claude Code (recommended: the Stop hook)

Click **Install** on the Claude card, or run `loopa install-hook --tool claude`. This merges into `~/.claude/settings.json`:

```json
{
  "hooks": {
    "Stop": [
      { "hooks": [{ "type": "command", "command": "/path/to/loopa trigger --event Stop --source claude" }] }
    ]
  }
}
```

Verify with `/hooks` inside Claude Code. Install is idempotent, upgrades a stale binary path (including v0.1's command without `--source`) in place, refuses to touch invalid JSON, and **Remove** deletes only Loopa's entry.

### Codex

Click **Install** on the Codex card, or run `loopa install-hook --tool codex`. Codex's `notify` setting runs a program when an agent turn completes; Loopa adds one line at the top of `~/.codex/config.toml` (top-level TOML keys must precede any `[section]`, so top-of-file is always safe):

```toml
# Loopa: victory sound when a Codex turn completes
notify = ["/path/to/loopa", "trigger", "--event", "AgentTurnComplete", "--source", "codex"]
```

Codex appends a JSON payload as an extra argument; `loopa trigger` ignores arguments it doesn't know. If your config already has a *different* notify command, Loopa refuses to overwrite it and shows the snippet so you can combine them yourself.

### Gemini CLI (manual setup)

Gemini CLI has no hook API Loopa can safely edit, so this is an honest shell wrapper — the sound fires when a `gemini` run ends. Copy from the card or `loopa copy-hook --tool gemini`, paste into `~/.zshrc` (or `~/.bashrc`), open a new shell:

```zsh
# Loopa: victory sound when a Gemini CLI run ends
gemini() { command gemini "$@"; /path/to/loopa trigger --event GeminiHook --source gemini; }
```

Detection is real: the card only says Connected if the wrapper is actually in your shell profile.

### Grok (experimental)

Same wrapper approach, marked **Experimental** because Grok's CLI landscape shifts. Adjust the command name to whatever your Grok CLI binary is called. `loopa copy-hook --tool grok` prints it; `loopa test-hook --tool grok` proves the counting works regardless.

## Website: accounts, profiles, leaderboards

The website lives in `web/` and makes the "reverse Strava" part real. It is **optional** — the app never requires it.

```sh
cd web
npm install
npm run dev          # http://localhost:3000
```

- **Sign in** (`/login`): dev-mode auth — pick a username and it's yours. No passwords, no email. (A real deployment would swap in proper auth; the data model doesn't care.)
- **Settings** (`/settings`): shows the token to paste into the app's Account section, or run the printed `loopa signin` command.
- **Profile** (`/profile/<username>`): tickets, streak, victory noise, loops, top tool, last active.
- **Leaderboard** (`/leaderboard`): ranked by tickets completed. Victory noise is displayed but deliberately doesn't rank — leaving the music on all night is dedication, not productivity.

Storage is SQLite via Node's built-in `node:sqlite` (file at `web/data/loopa.db`, gitignored). No env vars needed for dev.

### Sync semantics

- Sign-in is opt-in; while signed in, the app auto-syncs after each trigger and on **Sync now**.
- Offline? Events queue locally (capped at 500) and sync later.
- Idempotent end to end: event UUIDs dedupe server-side (`accepted`/`duplicates` counts), and the two lifetime counters (victory noise, loops) are MAX-merged so re-sending never inflates anything. Syncing the same event twice does not double-count.
- The server drops malformed events and timestamps from the future, and caps 500 events per request. No serious anti-cheat — this is a goofy social tracker, not a standardized test.

## Privacy

**Loopa never uploads your code, prompts, repository contents, raw local file paths, or selected audio files.** If you sign in, Loopa syncs lightweight completion stats and event metadata for profiles and leaderboards. The complete synced payload per event:

```json
{ "event_id": "uuid", "source": "claude", "event_name": "Stop", "occurred_at": "…", "project_alias": null }
```

plus two lifetime counters (victory-noise seconds, loops finished). `project_alias` is reserved for user-chosen aliases and is currently always null. Signed out, Loopa makes zero network requests.

Local state lives in `~/Library/Application Support/Loopa/`: `state.json` (settings + stats), `events.json` (recent completions, capped), `events.log` (small human-readable log), `loopa-ping.wav` (the generated built-in sound), `loopa.sock` (CLI↔app socket).

## Manual test flow

1. Launch Loopa (`.build/release/loopa`).
2. Confirm the popover shows **Loopa Ping** as the current sound, state pill **Ready**.
3. Run `loopa trigger --event Stop --source claude`.
4. Confirm the ping starts looping.
5. Trigger again while it plays — confirm no restart, ticket count goes up.
6. Stop from the popover; trigger again — confirm playback resumes from the saved position.
7. Change volume; confirm it applies live.
8. In **Coding tools**, hit **Test** on Claude, Codex, Gemini, and Grok — watch the per-source counts in `loopa status`.
9. Run the web app (`cd web && npm run dev`), sign in at `http://localhost:3000/login`, copy the `loopa signin` command from `/settings` and run it.
10. `loopa sync` — confirm your profile and the leaderboard update.
11. `loopa sync` again — confirm `0 new event(s)`; nothing double-counts.

## Current limitations

- Local audio + built-in ping only; Apple Music and Spotify are visible but disabled (see Sound).
- Gemini/Grok integrations are exit-of-run wrappers, not per-turn hooks — their CLIs don't expose more.
- Website auth is dev-mode (username = account); deploy-grade auth is future work.
- Loop counting restarts the file each pass, so there's a barely-perceptible gap at the loop point.
- Notifications go through `osascript`, so Notification Center attributes them to Script Editor.
- Streaks are computed in UTC. Complain to the sun.

## Future ideas

- **Spotify** and **Apple Music** as real providers (the sound-source model and playback interface are already shaped for it).
- Better sound packs — more built-in chimes, per-tool sounds.
- Project aliases — opt-in, user-named project identity on profiles (the schema already carries the field).
- Friend/team leaderboards.
- A rickroll preset, if and only if a connected music provider makes it legal.
