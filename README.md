# Loopa 🎶

> **The reverse Strava for engineers.**

Loopa is a tiny Mac menu-bar companion for [Claude Code](https://claude.com/claude-code). When Claude Code finishes a run, it pokes Loopa. Loopa starts (or resumes) your victory song, loops it until *you* turn it off, and quietly tallies your session: tickets completed, song loops finished, and total victory-noise time.

The joke, and the feature: if Claude finishes another ticket while the music is already playing, the song does **not** restart. It just keeps going, and Loopa counts another ticket. Strava measures your effort. Loopa measures how long the machine has been doing your job.

Everything is local. No accounts, no cloud, no analytics, no network access.

## Requirements

- macOS 13 or later (Apple Silicon or Intel)
- Xcode Command Line Tools (Swift 5.9+): `xcode-select --install`

## Install & run

```sh
git clone <this repo> loopa && cd loopa
swift build -c release
.build/release/loopa            # launches the menu-bar app (music note icon)
```

Optionally put the CLI on your PATH so `loopa` works anywhere:

```sh
ln -s "$(pwd)/.build/release/loopa" /usr/local/bin/loopa
```

Or build a proper double-clickable app bundle (menu-bar only, no Dock icon):

```sh
./scripts/build-app.sh          # produces dist/Loopa.app
open dist/Loopa.app
```

The same binary is both the app and the CLI: run it with no arguments to get the menu-bar app, or with a subcommand (`trigger`, `stop`, `status`, `volume`) to talk to the running app.

## Selecting a song

1. Click the music-note icon in the menu bar.
2. Click **Choose…** next to “Current sound” and pick any local audio file (mp3, m4a, wav, aiff, and other formats AVFoundation understands).
3. Drag the volume slider where you like it. Volume affects only Loopa's playback and persists across restarts.

If a trigger arrives before you've picked a sound, Loopa still counts the ticket and shows a clear “No sound selected” state — it never crashes over silence.

## CLI

```sh
loopa trigger --event Stop   # count a finished ticket; start/continue the music
loopa stop                   # stop playback (saves the resume position)
loopa status                 # print session stats
loopa volume 40              # set volume (0–100)
loopa install-hook           # add the Claude Code Stop hook (backs up settings first)
```

If the app isn't running, commands don't silently fail: `trigger` records the ticket as pending (it's counted, and the music starts, the next time you open Loopa), `status` reads stats from disk, and `volume` saves the setting for the next launch.

## Hooking up Claude Code

Loopa listens for Claude Code's **Stop** hook — it fires when Claude finishes responding, which maps nicely to “ticket done.”

The easiest path: open the Loopa popover → **Claude hook** → **Install hook** (or run `loopa install-hook`). It merges the hook into `~/.claude/settings.json` non-destructively and makes a timestamped backup first. Prefer to do it by hand? **Copy snippet** puts this on your clipboard (with the real path to your binary):

```json
{
  "hooks": {
    "Stop": [
      {
        "hooks": [
          {
            "type": "command",
            "command": "/path/to/loopa trigger --event Stop"
          }
        ]
      }
    ]
  }
}
```

Merge it into `~/.claude/settings.json`, then run `/hooks` inside Claude Code to verify the hook is registered. Note: Claude Code hooks use the absolute path, so if you rebuild or move the binary, re-run **Install hook** — it updates the existing entry in place.

## Manual test flow

1. Open Loopa (`.build/release/loopa` or `open dist/Loopa.app`).
2. Select a local song from the popover.
3. Set the volume.
4. Run `loopa trigger --event Stop`.
5. Confirm the song starts and loops.
6. Run the trigger command again while the music is playing.
7. Confirm the song does **not** restart, and the ticket count increments.
8. Click **Stop music** in the widget.
9. Confirm playback stops and the resume position is saved (visible in `loopa status`).
10. Run `loopa trigger --event Stop` again.
11. Confirm playback resumes from the saved position.
12. Confirm the popover stats (tickets, loops, victory noise) update.

**Reset session** clears the stats and timestamps but keeps your song, volume, and preferences.

## Privacy / local-only

Loopa stores everything in `~/Library/Application Support/Loopa/`:

- `state.json` — song selection, volume, session stats, resume position
- `events.log` — a small capped log of recent triggers/stops/loops
- `loopa.sock` — the local Unix socket the CLI uses to talk to the app

Nothing ever leaves your machine. Loopa makes no network requests at all.

## Current limitations

- Local audio files only — no streaming sources yet.
- One song at a time; no playlists.
- Loop counting restarts the file on each pass, so there's a barely-perceptible gap at the loop point.
- Stats are per-session and reasonably accurate, not lab-grade telemetry.
- Notifications are delivered via `osascript`, so they're attributed to Script Editor in Notification Center.
- The binary is ad-hoc signed; Gatekeeper may ask once on first launch of `dist/Loopa.app`.

## Future ideas

- **Spotify (or Apple Music) as a sound source** — the playback layer is a small interface (`play(from:)`, `pause()`, `currentTime`, volume), so a provider that resumes a Spotify track could slot in without touching the trigger/stats logic. Kept out of v0.1 to avoid OAuth/Premium requirements.
- Per-day stats history and a tiny “weekly victory report.”
- Different songs for different hook events (e.g., a sadder loop for `SessionEnd`).
- Launch-at-login toggle.
