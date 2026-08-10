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
./scripts/dev-run.sh                 # THE dev launch: builds release + starts the menu-bar widget
./scripts/dev-run.sh status          # any arguments go to the loopa CLI instead

./scripts/build-app.sh               # dist/Loopa.app (no Dock icon)
./scripts/package-dmg.sh             # dist/Loopa-<VERSION>.dmg
./scripts/package-dmg.sh --publish   # + copies it to web/public/downloads/ → live homepage button
```

The executable product is lowercase **`loopa`** (it doubles as the CLI users type), so `swift run loopa` or `.build/release/loopa` also work — `swift run Loopa` never will; SwiftPM rejects the product name before Loopa's code runs. Exactly one GUI process can own the menu bar: it holds a kernel `flock` in Application Support (crash-safe — the lock dies with the process), and a second launch simply asks the running instance to open its status-item menu and exits. If a Loopa process is alive but wedged, the second launch says so instead of stealing the socket.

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

**Spotify works (v0.7).** Click **Change** on Done, Paused, or Working, then **Connect Spotify**. Loopa opens Spotify authorization in the browser and receives the callback automatically on an ephemeral `127.0.0.1` loopback port; normal users never need Terminal, tokens, environment files, or a client secret. After connecting, the chooser searches Spotify's real catalog and shows artwork, title, artist, album, duration, and explicit status before an explicit Done/Paused/Working assignment. Authorization uses PKCE and only playback-state scopes; refresh/access tokens live in the macOS Keychain and are never synced; token refresh is single-flight (Spotify rotates refresh tokens, so concurrent refreshes could invalidate each other), a refresh can't resurrect a connection the user disconnected mid-flight, and a refresh token Spotify explicitly rejects drops to a clean "Reconnect Spotify" state instead of retrying forever. The picker separates **authorized** from **playback-ready**: it probes for an actual Spotify device and says which of the two you have. Spotify Web API playback is preferred, requires Premium and an available Spotify device, and supports pause/resume, seek, volume, and now-playing polling; if the device disappears mid-song the widget goes honestly to Stopped instead of claiming "Playing" forever. If Web playback fails and Spotify Desktop is installed, Loopa falls back to controlling the app — but never silently: Now Playing says "via the Spotify app" and Copy Diagnostics records the safe failure category. A macOS Automation denial is reported as exactly that (with an Open Settings button), never as fake playback. Pasted Spotify URLs/URIs still work without OAuth through public oEmbed metadata. Presets perform a connected Spotify search and never auto-assign or bundle audio.

Honest limitations: the distributed app must ship a public Spotify Client ID whose Spotify dashboard registers `http://127.0.0.1:8888/callback`. Until one is supplied, the normal Sounds flow shows a concise "Spotify connection isn't available in this development build" — no Client ID field, no OAuth jargon in the user's face (the developer override lives in **Settings → About → Developer**, and only in builds with no bundled ID; see [Spotify setup (developers)](#spotify-setup-developers)). Spotify may restrict unapproved development apps to allow-listed users. Web playback control requires Premium and an active device; Loopa explains both states and offers Open Spotify / Check again. Track-finished events are not counted as Loopa loops. The Desktop fallback's first control attempt triggers macOS's automation prompt. **Apple Music** remains blocked on signing and the MusicKit entitlement.

### Spotify setup (developers)

Normal users never supply a Client ID — it ships in the packaged app. The connection is a single **Connect Spotify** button that opens the browser, PKCE-authorizes, and stores tokens in the Keychain (no client secret, ever).

To test the OAuth path from a `swift build`/dev-run binary (which has no bundled identity):

1. Create an app in the [Spotify Developer Dashboard](https://developer.spotify.com/dashboard).
2. Add exactly this redirect URI: `http://127.0.0.1:8888/callback`. Loopa listens on 127.0.0.1 port 8888; if that port is busy, Connect Spotify reports it clearly instead of failing silently.
3. No client secret is used — do not configure one.
4. Copy the app's **Client ID** into **Settings → About → Developer → Spotify Client ID**, then Save. (It persists in `UserDefaults`, dev-only; a production build ignores it.)
5. Spotify keeps new apps in development mode — only allow-listed accounts (added under the app's Users settings) can authorize until the app is approved.

For a packaged/release build, inject the production Client ID at build time; it is baked into `Info.plist` and the Developer section disappears:

```sh
SPOTIFY_CLIENT_ID="<public client id>" ./scripts/build-app.sh    # or package-dmg.sh
```

No secret and no Client ID are committed to the repo (`build-app.sh` reads `SPOTIFY_CLIENT_ID` from the environment, defaulting to empty).

## The menu-bar surface

Loopa behaves like an ordinary Mac menu-bar utility, in the same interaction grammar as Ollama or Rectangle: **clicking the status item opens a native `NSMenu`; everything richer lives in a real Settings window.** The menu is stock macOS — system material, row heights, highlight, checkmarks, Escape/outside-click dismissal, accessibility — rebuilt from live state each time it opens. Top to bottom: a status line ("Listening · 2 agents" / "Waiting for the first agent event" / "No agents connected" / "Event channel failed"), a **Today** summary line when there's damage to report, an error line with its recovery action when something needs attention (or **Connect an Agent…** on a fresh install), then Now Playing — while sound plays: the track, an indented *why* line (agent event vs. manual play vs. simulated test, plus "via the Spotify app" when the desktop fallback is what's actually playing), and **Stop Music**; while stopped: what the Done sound is (or that it will resume mid-track) and a **Resume Music / Play Done Sound** item. Below that, a **Play Sound For** submenu with native checked items for Done / Paused / Working (mute Working chatter without opening anything), then Settings… (⌘,), About Loopa, and Quit Loopa (⌘Q). Playback state changes swap menu *items*, never a window's geometry. The menu carries no custom views and no branding — Loopa's identity lives in the icon, the wording, and its windows.

Everything else lives in a real macOS **Settings window** (⌘, or the menu's Settings… item): toolbar tabs for **General** (Launch at Login, notifications, session goal/reset, today's full stats), **Agents** (Connect / Repair / Simulate / Uninstall with the Advanced snippets), **Sounds** (the three assignments with previews, volume, the picker as a sheet, and Spotify connect/disconnect), **Account** (optional sign-in + dashboard handoff), and **About** (version, build kind, manual update check, safe Copy Diagnostics). The window closes on Escape or ⌘W, keeps only its close button, and every text field gets a working Edit menu (⌘C/⌘V) — the app installs a proper main menu even though it never shows in the menu bar. Settings is where the neutral-first appearance with **orange as the single signal color** lives; green keeps exactly one meaning — *verified by real hook traffic*.

The agent list is deliberately just **Claude Code, Codex, and Gemini CLI**; Grok remains available via the CLI (`loopa copy-hook/test-hook --tool grok`) without cluttering the app.

**First run:** Loopa opens Settings on the Agents pane — connecting an agent is the one step it can't default for you; sounds come preloaded and the menu needs no tour. No website visit required for Loopa to work.

## Connecting agents

Settings → Agents (or onboarding step 1): per-tool **Connect / Repair / Simulate / Uninstall**, with raw snippets demoted to an Advanced disclosure. Every automatic edit backs up the config first, never touches unrelated settings, refuses invalid config, and repairs stale binary paths. Simulate never edits config and never records stats. Statuses are genuinely detected and honestly *tiered*: config on disk earns at most "Installed"; the green **Connected** pill appears only after a real hook event has reached Loopa (the row shows when). The full ladder: Not found (tool not detected on this Mac) / Not connected / Installed (awaiting first real event) / Connected (verified by traffic) / Needs repair (stale binary path) / Manual setup / Experimental / Config error. Duplicate hook registrations can't double-count — identical events within 1.5s collapse to one — and an event with an unknown type is rejected, never guessed into a ticket. Claude installs three hooks (Stop / Notification / UserPromptSubmit) which is what powers Paused/Working and the idle stats; Codex gets a `notify` line (Done only); Gemini/Grok are honest shell wrappers.

Events that fire while Loopa is closed are recorded as pending and counted exactly once at the next launch; only a completion from the last 10 minutes also starts music — last Tuesday's ticket counts silently.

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
