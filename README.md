# Loopa 🎶 — v0.7

> **reverse Strava for engineers**

Loopa is a Mac menu-bar music widget for agentic coding. It plays the wrong song at the right time: when Claude Code, Codex, Gemini CLI, or Grok finishes a run, needs permission, or starts working. The song loops until *you* stop it — another ticket landing mid-song doesn't restart anything, it just counts.

Play music when your coding agent finishes. Track the damage later.

The widget is the product. The website (dashboard, profiles, friends, badges, archetypes, leaderboards) is the optional "want to see your gremlin stats?" layer — Loopa is fully functional signed out, with zero network requests.

## Requirements

- macOS 13+ (Apple Silicon or Intel), Xcode Command Line Tools (`xcode-select --install`)
- Website (optional): Node.js 24+ (built-in `node:sqlite`; no other services)

## Build, run, package (developers)

```sh
git clone <this repo> loopa && cd loopa
swift build -c release
.build/release/loopa                 # menu-bar widget (music note icon)

./scripts/build-app.sh               # dist/Loopa.app (no Dock icon)
./scripts/package-dmg.sh             # dist/Loopa-<VERSION>.dmg
./scripts/package-dmg.sh --publish   # + copies it to web/public/downloads/ → live homepage button
```

`VERSION` is the single version source: it stamps the bundle and DMG name, and `build-app.sh` fails if the compiled fallback in `LoopaVersion.swift` drifts from it. Bundles get a real build number (git commit count), a generated app icon (drawn at build time by `scripts/make-icon.swift` — no binary assets in the repo), and honest build-kind metadata the app shows in **About Loopa** (version, unsigned-vs-signed, Launch at Login, a manual GitHub update check).

Signing and notarization are optional and env-driven — no credentials in the repo:

```sh
CODESIGN_IDENTITY="Developer ID Application: …" ./scripts/package-dmg.sh          # signed
CODESIGN_IDENTITY="…" NOTARY_PROFILE=<notarytool-profile> ./scripts/package-dmg.sh # + notarized (fails hard unless Apple says Accepted)
```

The public website never mentions cloning this repo — its download story is the homepage DMG button and `/download` setup guide (both honestly disabled when no build is published).

## The Agent Soundboard

Each agent state has its own sound, configured in the widget (and testable with ▶):

| State | Fires on | Default | Detection |
|---|---|---|---|
| **Done** | run/ticket finishes | Loopa Ping | Claude Code, Codex (Gemini/Grok via wrappers) |
| **Paused** | agent waits on a permission prompt | Alarm Ping | Claude Code only |
| **Working** | agent starts running | Off | Claude Code only |

Each slot can be: **Loopa Ping** or **Alarm Ping** (both synthesized — the repo ships zero audio assets), a **local file**, or a **folder playlist** (repeat one / in order / shuffle, plus "new track per event"). Unsupported states for a tool are labeled as such in the UI — nothing pretends.

Behavior rules (the point of the product):

- Done retrigger while the Done sound plays → no restart, ticket counts, song keeps going.
- The Paused alarm interrupts whatever's playing; answering the prompt silences it; the Done music's position is remembered separately per state, so the next completion resumes mid-song.
- Stop Music is always visible and stops immediately, saving the resume position.
- Missing file / empty folder / deleted track → clean fallback to Loopa Ping with a plain message. No crashes, no silence.
- Volume is Loopa-only (never system volume) and applies live.

**Spotify works (v0.7).** Click **Change** on Done, Paused, or Working, then **Connect Spotify**. Loopa opens Spotify authorization in the browser and receives the callback automatically on an ephemeral `127.0.0.1` loopback port; normal users never need Terminal, tokens, environment files, or a client secret. After connecting, the chooser searches Spotify's real catalog and shows artwork, title, artist, album, duration, and explicit status before an explicit Done/Paused/Working assignment. Authorization uses PKCE and only playback-state scopes; refresh/access tokens live in the macOS Keychain and are never synced. Spotify Web API playback is preferred, requires Premium and an available Spotify device, and supports pause/resume, seek, volume, and now-playing polling. If Web playback is unavailable and Spotify Desktop is installed, Loopa retains the AppleScript fallback. Pasted Spotify URLs/URIs still work without OAuth through public oEmbed metadata. Presets perform a connected Spotify search and never auto-assign or bundle audio.

Honest limitations: the distributed app must ship a public Spotify Client ID whose Spotify dashboard registers `http://127.0.0.1/callback` (Spotify permits a dynamic port for loopback IP literals). Until one is supplied, local development builds expose a GUI-only Client ID field in the Spotify chooser (no secret and no Terminal). Spotify may restrict unapproved development apps to allow-listed users. Web playback control requires Premium and an active device; Loopa explains both states and offers Open Spotify / Refresh devices. Track-finished events are not counted as Loopa loops. The Desktop fallback's first control attempt triggers macOS's automation prompt. **Apple Music** remains blocked on signing and the MusicKit entitlement.

## The widget

v0.7 chrome: a custom borderless floating panel (rounded, blurred, shadowed — no NSPopover nub) that behaves like a normal menu-bar utility: toggles from the icon, closes on outside clicks *and* Escape *and* app deactivation (file pickers hold it open), with event monitors installed only while visible. Sections expand instantly and stay pinned below the menu-bar icon; animation is intentionally disabled to avoid AppKit/SwiftUI resize jitter and naturally respects Reduce Motion. Now Playing is a real mini player: a large (148px) centered cover with title and source-aware subtitle beneath it ("Loopa Ping / Built-in sound", "bellyache / Billie Eilish · Spotify", "track / Folder playlist · Shuffle" — no duplicated labels), a full-width scrubber that seeks (including Spotify), centered transport (shuffle · previous · play/pause · next · repeat-one; previous/next/shuffle disabled for single sounds, repeat shown active where looping is inherent), and an always-obvious **Stop Music** button. Below it: the soundboard, volume, connected agents, Today stats, and account/sync with an **Open Dashboard** handoff.

The widget's agent list is deliberately just **Claude Code, Codex, and Gemini CLI**, each with a one-click Connect (or Copy setup for Gemini) right on the row; Grok remains available via the CLI (`loopa copy-hook/test-hook --tool grok`) without cluttering the widget.

**First run:** the popover opens itself with a three-step onboarding — pick/test sounds, connect agents (one-click for Claude/Codex, copy-setup for Gemini/Grok), and an explicitly skippable account step. No website visit required for Loopa to work.

## Connecting agents

Popover → Connected agents (or onboarding step 2): per-tool **Connect / Repair / Test / Uninstall**, with raw snippets demoted to an Advanced disclosure. Every automatic edit backs up the config first, never touches unrelated settings, refuses invalid config, and repairs stale binary paths. Test never edits config. Statuses (Connected / Not connected / Needs update / Manual setup / Experimental / Invalid config) are genuinely detected. Claude installs three hooks (Stop / Notification / UserPromptSubmit) which is what powers Paused/Working and the idle stats; Codex gets a `notify` line (Done only); Gemini/Grok are honest shell wrappers.

Automated tests use `LOOPA_TEST_HOME` injection — real user configs are never touched.

## CLI

```sh
loopa trigger [--event E] [--source S] [--type T]   # report an agent signal
loopa stop | skip | volume 40 | goal 5 | status
loopa test-sound done|paused|working                 # preview, no stats recorded
loopa install-hook / uninstall-hook --tool claude|codex
loopa copy-hook / test-hook --tool <tool>
loopa signin --server URL --token TOKEN | signout | sync
loopa mode <completion|reverse|permissionAlarm>      # legacy: maps onto the soundboard
```

Canonical event model: `completion` (agent_work_finished), `work_start`, `permission_wait_start`, `permission_wait_end`, `work_end`, `playback_start/stop` — tool events map into it; sources stay claude/codex/gemini/grok/manual/unknown. v0.1-era `loopa trigger --event Stop` still counts as a claude completion. v0.4 state files migrate automatically (old mode → the matching soundboard slot, old resume position → Done-state memory).

## Website

```sh
cd web && npm install && npm run dev   # http://localhost:3000
```

- **Homepage** sells the widget: hero copy, an interactive no-audio widget demo (Done/Paused/Working buttons, fake scrubber), and the real DMG download.
- **Login** is a normal minimal auth page: username/password is the primary path, while Google/Apple/GitHub are only mentioned in a quiet “coming later” note (no fake OAuth). It includes show/hide and proper `autocomplete` attributes for password managers, create-account with confirm-password validation, and access-token sign-in demoted to a small link. Changing a password requires the current one.
- **Profiles** have avatars: uploads (PNG/JPEG/WebP ≤ 2 MB, stored in gitignored `web/data/avatars/`; object storage is the documented production path; EXIF stripping is a documented limitation) or deterministic album-cover defaults (waveform bars + hue from the username). Avatars appear on profiles, cards, leaderboards, and friends.
- Dashboard, leaderboards (paginated, 25/page), activity (paginated), friends, recap, settings, privacy, terms carry over from v0.4 with the personality layer intact.
- **v0.6 identity pass**: deeper black surfaces with a single confident green accent, sticky nav with real active states (`aria-current`), an account dropdown (profile/dashboard/settings/sign out), a subtle equalizer background that respects `prefers-reduced-motion`, and a restructured settings page (Profile / Account / Privacy / Connected app / Developer) with the dev-architecture copy collapsed into a details block. Accounts can attach an optional email (sign-in alias, never public). The app-connect command builds its URL from `NEXT_PUBLIC_APP_URL` or the request origin — localhost only appears when you're actually on localhost — and the token is masked by default with copy/reveal/regenerate controls.

### Performance notes

Leaderboards use bulk `GROUP BY` aggregates (`profileStatsBulk`) instead of per-user query storms; events/badges/friendships have covering indexes; leaderboard and activity views are paginated. Documented deferred optimizations: streaks are still computed per-user (bounded, index-backed), the full board ordering is computed before slicing (materialized per-user aggregates would make it one `ORDER BY … LIMIT`), and the weekly-chaos board queries weekly stats per eligible user.

## Privacy

**Loopa never uploads code, prompts, model outputs, repository contents, raw local file paths, selected audio files, or machine paths.** Per event, sync sends exactly: id, source, event name/type, timestamp, optional idle/duration seconds — plus five lifetime counters. The server schema has no columns for anything else. Signed out: zero network requests. Avatars, visibility controls, and the fake-serious ratings disclaimer are covered at `/privacy` and `/terms`.

## Current limitations

- Paused/Working detection is Claude Code-only; other tools honestly report Done only.
- Spotify connection is a local music-provider authorization, never Loopa identity login. Apple Music remains deferred.
- Avatar uploads aren't re-encoded (EXIF survives); crop before uploading if that matters.
- Identity OAuth (Google/Apple/GitHub) is UI-ready but not configured; dev auth is username/password.
- Streaks/"night" windows are UTC-based approximations.
- DMGs are unsigned dev builds until signing credentials exist.

## Future ideas

Apple Music provider · OAuth identity providers · signed/notarized hosted DMG + update check · materialized leaderboard aggregates · per-tool soundboard overrides · sound packs · project aliases · team leaderboards.
