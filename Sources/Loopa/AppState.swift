import AppKit
import Combine

/// What the agent is doing, as far as Loopa can tell from hook events.
enum AgentDisplayStatus: String {
    case working = "Working"
    case done = "Done"
    case paused = "Paused"
    case idle = "Idle"
    case unknown = "Unknown"
}

/// Why something is playing right now — surfaced in the player so automatic
/// playback, manual plays, and simulated tests never get confused.
enum PlaybackTrigger {
    case agent(source: String)
    case manual
    case simulated(source: String)
}

/// A concrete recovery step attached to an error, rendered as a button next
/// to the message instead of leaving the user to guess.
enum RecoveryAction {
    case reconnectSpotify
    case openSpotifyApp
    case openAutomationSettings
    case chooseSound(AgentSoundState)

    var buttonLabel: String {
        switch self {
        case .reconnectSpotify: "Reconnect Spotify"
        case .openSpotifyApp: "Open Spotify"
        case .openAutomationSettings: "Open Settings"
        case .chooseSound: "Choose sound"
        }
    }
}

/// Which mechanism is actually making sound right now. Surfaced in Now
/// Playing and diagnostics so a Web-API failure that fell back to the desktop
/// app is never silently passed off as the normal path.
enum PlaybackPath: String {
    case builtIn = "Built-in sound"
    case localFile = "Local file"
    case localFolder = "Folder playlist"
    case spotifyWeb = "Spotify Web API"
    case spotifyDesktop = "Spotify desktop app"
}

/// Single source of truth while the app is running. State mutations happen on
/// the main queue; blocking network work (sync/sign-in) runs off-main and
/// marshals state access through `DispatchQueue.main.sync`.
///
/// Playback follows the soundboard model: each agent state (Done / Paused /
/// Working) has its own SoundSetting, and `activeState` tracks whose sound is
/// currently playing. Track/position memory is per-state so Done retriggers
/// resume mid-song no matter what alarmed in between.
final class AppState: NSObject, ObservableObject {
    @Published var data: LoopaData
    @Published var isPlaying = false
    @Published var activeState: AgentSoundState?
    @Published var agentStatus: AgentDisplayStatus = .unknown
    @Published var agentSource: String?
    @Published var lastError: String?
    @Published var lastErrorAction: RecoveryAction?
    @Published var playbackTrigger: PlaybackTrigger?
    @Published var toolLastHeard: [Tool: Date] = [:]
    @Published var syncMessage: String?
    @Published var isSyncing = false
    @Published var toolStatuses: [Tool: ToolStatus] = [:]
    @Published var currentArtwork: NSImage?
    @Published var currentTitle: String?
    @Published var currentArtist: String?
    @Published var showCatalogPicker = false
    @Published var catalogTarget: AgentSoundState = .done
    @Published var playbackPath: PlaybackPath?

    /// Set by AppDelegate: opens the status-item menu (used when a second
    /// launch or a re-open should reveal the running app).
    var onReveal: (() -> Void)?
    /// Set by AppDelegate: opens the Settings window on a given tab. All
    /// configuration lives there; the menu only ever links to it.
    var openSettings: ((SettingsTab) -> Void)?
    /// Set by AppDelegate: whether the menu-bar icon is actually on screen.
    var isStatusItemVisible: (() -> Bool)?
    /// False when the IPC socket failed to start — agent hooks can't reach us.
    private(set) var ipcAvailable = true
    /// Whether the tool_decision OTel listener bound its port (the primary,
    /// prompt permission-resolution path). False → hook fallback only.
    var otelReceiving = false
    /// Safe category of the last Web-API play failure that fell back to the
    /// desktop app (for diagnostics; never the raw payload).
    private(set) var lastWebFallbackReason: String?

    private let audio = AudioController()
    private var playbackStartedAt: Date?
    private var playbackSegmentStartedAt: Date?
    // Spotify desktop playback (SpotifyDesktop.swift). When active, position/
    // duration/metadata come from 1s AppleScript polls instead of AVAudioPlayer.
    private var spotifyActive = false
    private var spotifyWebActive = false
    private var spotifyPosition: Double = 0
    private var spotifyDuration: Double = 0
    private var spotifyArtworkURL: String?
    private var spotifyPollMisses = 0
    /// Guards the async Spotify start against a stop that races it. A Spotify
    /// alarm sets `isPlaying`/`activeState` only after a network (or AppleScript)
    /// round-trip, so a permission that resolves mid-request would otherwise
    /// slip past the synchronous stop and leave the music playing. Every start
    /// captures this token; any stop bumps it; the start refuses to activate —
    /// and pauses defensively — when its token is stale.
    private var spotifyStartToken = 0
    private var ticker: Timer?
    private var ticksSinceSave = 0

    // Duplicate suppression: identical (type, source, event) within this
    // window counts once. Kills double-fires from duplicated hook entries
    // without eating genuinely distinct completions.
    private var recentEventKeys: [String: Date] = [:]
    private static let duplicateWindowSeconds: Double = 1.5

    // Idle tracking (in-memory; folded into stats when a window closes).
    private var pendingPermissionWaits: [String: Date] = [:]
    private var postTicketIdleStartedAt: Date?
    private static let idleCapSeconds: Double = 4 * 3600

    // Paused/permission playback waits out a short grace window: a quick
    // approval never triggers an annoying music fragment. Generation-guarded
    // so a canceled or superseded timer can never start the alarm later.
    private var pausedGraceWorkItem: DispatchWorkItem?
    private var pausedGraceGeneration = 0
    private static let pausedGraceSeconds: Double = 1.5
    /// Pending completions older than this still count, but don't start music
    /// on launch — a victory song for last Tuesday's ticket is just confusing.
    private static let pendingPlaybackWindowSeconds: Double = 10 * 60

    override init() {
        Persistence.ensureDirectory()
        data = Persistence.loadData()
        super.init()
        audio.onTrackFinished = { [weak self] in self?.trackFinished() }
        primeStoppedPlayer()
        // Pending triggers are applied by AppDelegate once the IPC socket is
        // live, so launch-time playback can't race hook delivery.
    }

    // MARK: - Display helpers

    /// Playback pill. "Stopped", not "Paused" — "Paused" is what the *agent*
    /// does, and using the same word for both was genuinely confusing.
    var stateLabel: String {
        if isPlaying { return activeState == .paused ? "Alarm" : "Playing" }
        if doneMemory.resumePosition > 1 { return "Stopped" }
        return "Ready"
    }

    /// One line for the player: who or what caused the current sound.
    var playbackTriggerLabel: String? {
        guard isPlaying, let trigger = playbackTrigger, let state = activeState else { return nil }
        switch trigger {
        case .agent(let source):
            return "\(displayName(source)) · \(state.label)"
        case .manual:
            return "Manual play · \(state.label)"
        case .simulated(let source):
            return "Simulated test · \(displayName(source))"
        }
    }

    var doneMemory: PlaybackMemory { data.session.memory(for: .done) }

    /// Title/subtitle for the player section: the active sound, or the Done
    /// sound while stopped (that's what Start/resume will play).
    var displayState: AgentSoundState { activeState ?? .done }

    var currentSoundTitle: String {
        if let title = currentTitle, !title.isEmpty { return title }
        return Soundboard.title(for: data.config.sound(for: displayState), memory: data.session.memory(for: displayState))
    }

    /// Metadata rules: never repeat the title, always say where the sound
    /// comes from. "Loopa Ping / Built-in sound", "bellyache / Billie Eilish
    /// · Spotify", "track.mp3 / Local file", "song / Folder playlist · Shuffle".
    var currentSoundSubtitle: String {
        let setting = data.config.sound(for: displayState)
        let artist = (currentArtist?.isEmpty == false ? currentArtist : nil) ?? setting.providerItem?.artist
        switch setting.kind {
        case .builtInPing, .builtInAlarm:
            return "Built-in sound"
        case .localFile:
            return artist.map { "\($0) · Local file" } ?? "Local file"
        case .localFolderPlaylist:
            let base = "Folder playlist · \(setting.playlistMode.label)"
            return artist.map { "\($0) · \(base)" } ?? base
        case .spotify:
            // Say which path is actually playing — a desktop fallback is
            // allowed, but it is never passed off as the Web API.
            let base = playbackPath == .spotifyDesktop ? "Spotify · via the Spotify app" : "Spotify"
            return artist.map { "\($0) · \(base)" } ?? base
        case .appleMusicExperimental, .spotifyFuture:
            return "Not available"
        }
    }

    var displayedPlaySeconds: Double {
        var total = data.session.totalPlaySeconds
        if let started = playbackStartedAt { total += Date().timeIntervalSince(started) }
        return total
    }

    var displayedPermissionIdle: Double {
        var total = data.session.permissionIdleSeconds
        let now = Date()
        for start in pendingPermissionWaits.values {
            total += min(now.timeIntervalSince(start), Self.idleCapSeconds)
        }
        return total
    }

    var displayedPostTicketIdle: Double {
        var total = data.session.postTicketIdleSeconds
        if let started = postTicketIdleStartedAt {
            total += min(Date().timeIntervalSince(started), Self.idleCapSeconds)
        }
        return total
    }

    var topSource: (source: String, count: Int)? {
        data.session.completionsBySource.max { $0.value < $1.value }.map { ($0.key, $0.value) }
    }

    var unsyncedEventCount: Int {
        Persistence.loadEvents().filter { $0.syncedAt == nil }.count
    }

    // Disk-derived part of today's stats, invalidated by new events or a new
    // day — the widget rerenders every ticker second and must not re-decode
    // the event store each time.
    private var todayStatsCache: (day: Date, generation: Int, tickets: Int, permission: Double, post: Double)?
    private var eventStoreGeneration = 0

    /// Today's numbers from the local event store.
    func todayStats() -> (tickets: Int, permissionIdle: Double, postTicketIdle: Double) {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        if todayStatsCache?.day != today || todayStatsCache?.generation != eventStoreGeneration {
            var tickets = 0
            var perm: Double = 0
            var post: Double = 0
            for event in Persistence.loadEvents() where calendar.isDateInToday(event.occurredAt) {
                if event.eventType == .completion { tickets += 1 }
                if event.idleCategory == .permissionIdle { perm += event.idleSeconds ?? 0 }
                if event.idleCategory == .postTicketIdle { post += event.idleSeconds ?? 0 }
            }
            todayStatsCache = (today, eventStoreGeneration, tickets, perm, post)
        }
        let cached = todayStatsCache!
        return (cached.tickets, cached.permission + inFlightPermissionIdle(), cached.post)
    }

    private func inFlightPermissionIdle() -> Double {
        let now = Date()
        return pendingPermissionWaits.values.reduce(0) { $0 + min(now.timeIntervalSince($1), Self.idleCapSeconds) }
    }

    // MARK: - Scrubber

    var playbackPosition: Double {
        if spotifyActive { return spotifyPosition }
        return isPlaying ? audio.currentTime : data.session.memory(for: displayState).resumePosition
    }

    var playbackDuration: Double {
        if spotifyActive { return spotifyDuration }
        if displaySetting.kind == .spotify {
            return Double(displaySetting.providerItem?.durationMs ?? 0) / 1000.0
        }
        return audio.duration
    }

    func seek(to position: Double) {
        if spotifyActive {
            spotifyPosition = position
            if spotifyWebActive {
                Task { try? await SpotifyWebAPI.shared.seek(milliseconds: Int(position * 1000)) }
            } else {
                DispatchQueue.global(qos: .userInitiated).async { SpotifyDesktop.seek(to: position) }
            }
            objectWillChange.send()
            return
        }
        audio.seek(to: position)
        if !isPlaying {
            var memory = data.session.memory(for: displayState)
            memory.resumePosition = position
            data.session.setMemory(memory, for: displayState)
            save()
        }
        objectWillChange.send()
    }

    // MARK: - Playback core

    func canPlay(_ state: AgentSoundState) -> Bool {
        let setting = data.config.sound(for: state)
        guard setting.enabled else { return false }
        if setting.kind == .spotify {
            return (setting.providerItem != nil && (SpotifyTokenStore.load() != nil || SpotifyDesktop.isInstalled)) || SoundLibrary.ensurePing() != nil
        }
        return Soundboard.resolve(setting: setting, memory: data.session.memory(for: state)) != nil
            || SoundLibrary.ensurePing() != nil
    }

    /// Catalog picker assignment: a confirmed provider track becomes a
    /// state's sound, rendered exactly like local tracks.
    func assignProviderTrack(_ item: ProviderItem, to state: AgentSoundState) {
        updateSound(for: state) { setting in
            setting.kind = .spotify
            setting.enabled = true
            setting.providerItem = item
        }
        data.session.setMemory(PlaybackMemory(), for: state)
        if state == displayState, !isPlaying {
            currentTitle = item.title
            currentArtist = item.artist
            loadArtwork(fromURLString: item.artworkURL)
        }
        save()
    }

    /// Starts (or continues) the sound for a state. The core rule: triggering
    /// the same state while its sound is already playing does NOT restart it.
    private func play(state: AgentSoundState, freshEvent: Bool = false, forceRestart: Bool = false, trigger: PlaybackTrigger = .manual) {
        var setting = data.config.sound(for: state)
        guard setting.enabled else { return }

        if isPlaying, activeState == state, !forceRestart {
            playbackTrigger = trigger // latest cause, same song
            return // the music never stopped — that's the whole joke
        }
        if isPlaying, activeState != state {
            // Switching states: remember where the old sound was.
            if spotifyActive {
                spotifyActive = false
                if spotifyWebActive {
                    spotifyWebActive = false
                    Task { try? await SpotifyWebAPI.shared.pause() }
                } else {
                    DispatchQueue.global(qos: .userInitiated).async { SpotifyDesktop.pause() }
                }
            } else {
                saveActiveMemory()
                audio.pause()
            }
            foldElapsedPlayTime()
            isPlaying = false
        }

        // Degrade paths remember exactly what went wrong plus its fix; a clean
        // start clears any stale error.
        var pendingIssue: (message: String, action: RecoveryAction?)?

        if setting.kind == .spotify {
            if setting.providerItem != nil, SpotifyTokenStore.load() != nil || SpotifyDesktop.isInstalled {
                playSpotify(setting: setting, state: state, trigger: trigger)
                return
            }
            // No track assigned or Spotify gone: degrade like any missing sound.
            pendingIssue = setting.providerItem == nil
                ? ("No Spotify track assigned for \(state.label) — playing Loopa Ping instead.", .chooseSound(state))
                : ("Spotify isn't connected and the Spotify app isn't installed — playing Loopa Ping instead.", .reconnectSpotify)
            setting = SoundSetting(enabled: true, kind: .builtInPing)
        }

        var memory = data.session.memory(for: state)
        if freshEvent, setting.newTrackPerEvent, setting.kind == .localFolderPlaylist,
           let next = Soundboard.nextTrack(setting: setting, current: memory.trackPath) {
            memory = PlaybackMemory(trackPath: next.path, resumePosition: 0)
        }

        var url = Soundboard.resolve(setting: setting, memory: memory)
        var effectiveSetting = setting
        if url == nil {
            // Never crash into silence: degrade to the built-in ping.
            url = SoundLibrary.ensurePing()
            memory = PlaybackMemory()
            effectiveSetting = SoundSetting(enabled: true, kind: .builtInPing)
            pendingIssue = setting.kind == .localFolderPlaylist
                ? ("The \(state.label) playlist folder is empty or missing — playing Loopa Ping instead.", .chooseSound(state))
                : ("The \(state.label) sound file is missing (moved or deleted?) — playing Loopa Ping instead.", .chooseSound(state))
        }
        guard let url else {
            lastError = "No playable sound available."
            lastErrorAction = nil
            return
        }

        if effectiveSetting.kind == .localFolderPlaylist { memory.trackPath = url.path }
        // Alarms start at the top; music resumes where it left off.
        let position = effectiveSetting.kind == .builtInAlarm ? 0 : memory.resumePosition
        do {
            try audio.play(url: url, from: position, volume: data.config.volume)
            isPlaying = true
            activeState = state
            playbackTrigger = trigger
            playbackPath = switch effectiveSetting.kind {
            case .localFile: .localFile
            case .localFolderPlaylist: .localFolder
            default: .builtIn
            }
            lastError = pendingIssue?.message
            lastErrorAction = pendingIssue?.action
            playbackStartedAt = Date()
            playbackSegmentStartedAt = Date()
            data.session.setMemory(memory, for: state)
            loadMetadata(for: url, setting: effectiveSetting)
            startTicker()
        } catch {
            lastError = "Playback failed: \(error.localizedDescription)"
            lastErrorAction = nil
            Persistence.logEvent("error", detail: lastError)
        }
    }

    /// Starts (or resumes in place) an assigned Spotify track on the desktop
    /// app, pinned on repeat. Position lives inside Spotify — pause/resume
    /// keeps it, which gives us the same no-restart semantics as local sounds.
    private func playSpotify(setting: SoundSetting, state: AgentSoundState, trigger: PlaybackTrigger) {
        guard let item = setting.providerItem else { return }
        let uri = item.itemId
        let volume = Int(data.config.volume)
        if SpotifyTokenStore.load() != nil {
            spotifyStartToken += 1
            let token = spotifyStartToken
            Task { @MainActor [weak self] in
                guard let self else { return }
                do {
                    try await SpotifyWebAPI.shared.play(uri: uri)
                    // A stop (e.g. permission resolved) raced this request: the
                    // play command may have already landed, so pause it back
                    // rather than activate a track nothing is waiting on.
                    guard token == self.spotifyStartToken else {
                        try? await SpotifyWebAPI.shared.pause()
                        Persistence.logEvent("spotify-start-superseded", detail: "web — stop raced start, paused")
                        return
                    }
                    try? await SpotifyWebAPI.shared.setVolume(volume)
                    self.lastWebFallbackReason = nil
                    self.activateSpotify(item: item, state: state, web: true, trigger: trigger)
                } catch {
                    guard token == self.spotifyStartToken else { return }
                    if SpotifyDesktop.isInstalled {
                        // Fallback: the Spotify app on this Mac can still play
                        // it. Allowed, but never disguised — Now Playing and
                        // diagnostics report the path that actually worked.
                        self.lastWebFallbackReason = (error as? SpotifyAPIError)?.diagnosticCategory ?? "web-request-failed"
                        Persistence.logEvent("spotify-web-fallback", detail: self.lastWebFallbackReason)
                        self.playSpotifyDesktop(item: item, state: state, volume: volume, trigger: trigger)
                    } else {
                        self.lastError = error.localizedDescription
                        self.lastErrorAction = Self.recovery(for: error)
                    }
                }
            }
            return
        }
        playSpotifyDesktop(item: item, state: state, volume: volume, trigger: trigger)
    }

    /// The concrete fix for a Spotify failure, when Loopa knows one.
    private static func recovery(for error: Error) -> RecoveryAction? {
        switch error as? SpotifyAPIError {
        case .reconnect: .reconnectSpotify
        case .noActiveDevice: .openSpotifyApp
        default: nil
        }
    }

    private func playSpotifyDesktop(item: ProviderItem, state: AgentSoundState, volume: Int, trigger: PlaybackTrigger) {
        let uri = item.itemId
        spotifyStartToken += 1
        let token = spotifyStartToken
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            let current = SpotifyDesktop.nowPlaying()
            let result: SpotifyDesktop.CommandResult
            if let current, current.trackId == uri, !current.isPlaying {
                result = SpotifyDesktop.resume()
            } else if current?.trackId != uri {
                result = SpotifyDesktop.playTrack(uri: uri)
            } else {
                result = .ok // already playing this exact track — never restart it
            }
            if case .ok = result { SpotifyDesktop.setVolume(volume) }
            DispatchQueue.main.async {
                guard let self else { return }
                // Stop raced the AppleScript round-trip: don't claim playback;
                // pause the app back so a resolved permission leaves silence.
                guard token == self.spotifyStartToken else {
                    if case .ok = result {
                        DispatchQueue.global(qos: .userInitiated).async { SpotifyDesktop.pause() }
                        Persistence.logEvent("spotify-start-superseded", detail: "desktop — stop raced start, paused")
                    }
                    return
                }
                switch result {
                case .ok:
                    self.activateSpotify(item: item, state: state, web: false, trigger: trigger)
                case .notAuthorized:
                    // Claiming "Playing" here would be a lie — macOS blocked us.
                    self.lastError = "macOS is blocking Loopa from controlling Spotify. Allow Loopa under Privacy & Security → Automation."
                    self.lastErrorAction = .openAutomationSettings
                    Persistence.logEvent("error", detail: "spotify-automation-denied")
                case .failed:
                    self.lastError = "Couldn't start playback in the Spotify app. Open Spotify and try again."
                    self.lastErrorAction = .openSpotifyApp
                    Persistence.logEvent("error", detail: "spotify-desktop-failed")
                }
            }
        }
    }

    private func activateSpotify(item: ProviderItem, state: AgentSoundState, web: Bool, trigger: PlaybackTrigger) {
        isPlaying = true
        spotifyActive = true
        spotifyWebActive = web
        spotifyPollMisses = 0
        activeState = state
        playbackTrigger = trigger
        playbackPath = web ? .spotifyWeb : .spotifyDesktop
        lastError = nil
        lastErrorAction = nil
        playbackStartedAt = Date()
        playbackSegmentStartedAt = Date()
        currentTitle = item.title
        currentArtist = item.artist
        spotifyDuration = Double(item.durationMs ?? 0) / 1000.0
        loadArtwork(fromURLString: item.artworkURL)
        startTicker()
    }

    /// One AppleScript poll per ticker second while Spotify is active:
    /// position, duration, metadata, artwork — and if the user paused inside
    /// Spotify itself, Loopa respects it as a stop.
    private func pollSpotify() {
        if spotifyWebActive {
            Task { @MainActor [weak self] in
                guard let self, self.spotifyActive else { return }
                do {
                    guard let now = try await SpotifyWebAPI.shared.playback() else {
                        // No playback reported: the device likely vanished. A
                        // couple of misses is jitter; a streak means stopped.
                        self.registerSpotifyPollMiss(reason: "no active Spotify playback")
                        return
                    }
                    self.spotifyPollMisses = 0
                    self.spotifyPosition = Double(now.positionMs) / 1000
                    self.spotifyDuration = Double(now.item.durationMs ?? 0) / 1000
                    self.currentTitle = now.item.title
                    self.currentArtist = now.item.artist
                    if self.lastError != nil { self.clearError() } // polling recovered
                    if !now.isPlaying { self.spotifyStoppedExternally(reason: "paused in Spotify") }
                } catch {
                    // Once per failure, not once per second.
                    let message = error.localizedDescription
                    if self.lastError != message {
                        self.lastError = message
                        self.lastErrorAction = Self.recovery(for: error)
                    }
                    self.registerSpotifyPollMiss(reason: "Spotify polling failed", threshold: 5)
                }
            }
            return
        }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            let now = SpotifyDesktop.nowPlaying()
            DispatchQueue.main.async {
                guard let self, self.spotifyActive else { return }
                guard let now else {
                    self.registerSpotifyPollMiss(reason: "the Spotify app stopped answering")
                    return
                }
                self.spotifyPollMisses = 0
                self.spotifyPosition = now.positionSeconds
                self.spotifyDuration = now.durationSeconds
                self.currentTitle = now.title
                self.currentArtist = now.artist
                if now.artworkURL != self.spotifyArtworkURL {
                    self.spotifyArtworkURL = now.artworkURL
                    self.loadArtwork(fromURLString: now.artworkURL)
                }
                if !now.isPlaying {
                    self.spotifyStoppedExternally(reason: "paused in Spotify")
                }
            }
        }
    }

    /// Never leave the widget claiming "Playing" against a dead provider.
    private func registerSpotifyPollMiss(reason: String, threshold: Int = 3) {
        spotifyPollMisses += 1
        if spotifyPollMisses >= threshold {
            spotifyStoppedExternally(reason: reason)
        }
    }

    /// The user (or reality) changed Spotify outside Loopa. Loopa doesn't
    /// fight it: fold the stats, show Stopped, move on.
    private func spotifyStoppedExternally(reason: String) {
        guard isPlaying, spotifyActive else { return }
        spotifyActive = false
        spotifyWebActive = false
        spotifyPollMisses = 0
        foldElapsedPlayTime()
        isPlaying = false
        activeState = nil
        playbackTrigger = nil
        playbackPath = nil
        stopTicker()
        closePostTicketIdle(reason: reason)
        Persistence.logEvent("stop", detail: reason)
        save()
    }

    private func loadArtwork(fromURLString urlString: String?) {
        guard let urlString, let url = URL(string: urlString) else {
            currentArtwork = nil
            return
        }
        Task { @MainActor [weak self] in
            guard let (data, _) = try? await URLSession.shared.data(from: url) else { return }
            self?.currentArtwork = NSImage(data: data)
        }
    }

    private func saveActiveMemory() {
        guard let state = activeState, !spotifyActive else { return }
        var memory = data.session.memory(for: state)
        memory.resumePosition = audio.currentTime
        if let loaded = audio.loadedURL, data.config.sound(for: state).kind == .localFolderPlaylist {
            memory.trackPath = loaded.path
        }
        data.session.setMemory(memory, for: state)
    }

    func stopPlayback(reason: String, userInitiated: Bool = true) {
        // Any stop disarms a pending Paused grace — Stop Music (or Done /
        // Working) must never be followed by a late alarm. Done before the
        // isPlaying guard so it also covers "grace armed, nothing playing yet".
        cancelPausedGrace()
        // Invalidate any Spotify start still in flight so it can't activate (and
        // will pause itself) after this stop — even if nothing is playing yet.
        spotifyStartToken += 1
        guard isPlaying else { return }
        let owner = spotifyActive ? (spotifyWebActive ? "spotify-web" : "spotify-desktop") : "local"
        if spotifyActive {
            spotifyActive = false
            if spotifyWebActive {
                spotifyWebActive = false
                Task { try? await SpotifyWebAPI.shared.pause() }
            } else {
                DispatchQueue.global(qos: .userInitiated).async { SpotifyDesktop.pause() }
            }
        } else {
            saveActiveMemory()
            audio.pause()
        }
        let segmentSeconds = playbackSegmentStartedAt.map { Date().timeIntervalSince($0) }
        playbackSegmentStartedAt = nil
        foldElapsedPlayTime()
        isPlaying = false
        activeState = nil
        playbackTrigger = nil
        playbackPath = nil
        data.session.lastStopAt = Date()
        stopTicker()

        var evt = CompletionEvent(source: "manual", eventName: reason, eventType: .playbackStop,
                                  durationSeconds: segmentSeconds)
        if userInitiated, let idle = closePostTicketIdle(reason: "user stopped music") {
            evt.idleCategory = .postTicketIdle
            evt.idleSeconds = idle
        }
        recordEvent(evt)
        Persistence.logEvent("stop", detail: "\(reason) owner=\(owner)")
        save()
    }

    /// Resume/start from the widget: plays the Done sound (the main music).
    func resumeFromWidget() {
        guard !isPlaying else { return }
        play(state: .done, trigger: .manual)
        Persistence.logEvent("resume", detail: "from widget")
        save()
    }

    /// Preview a state's sound without touching stats or agent status.
    func previewSound(_ state: AgentSoundState) {
        var setting = data.config.sound(for: state)
        if !setting.enabled {
            // Previewing an Off sound is a legitimate "what would this be" ask.
            setting.enabled = true
            data.config.setSound(setting, for: state)
            play(state: state, forceRestart: true, trigger: .manual)
            setting.enabled = false
            data.config.setSound(setting, for: state)
        } else {
            play(state: state, forceRestart: true, trigger: .manual)
        }
        Persistence.logEvent("preview", detail: state.rawValue)
        save()
    }

    /// A Test button's simulated completion: exercises the real playback path
    /// end to end without recording stats or events — the numbers only ever
    /// come from real hook traffic. The agent-status header stays untouched:
    /// it reports only what real hooks said, and the player labels this play
    /// "Simulated test".
    func simulateEvent(for tool: Tool) -> String {
        guard data.config.doneSound.enabled else {
            return "Simulated a \(tool.displayName) completion. The Done sound is off, so real completions will count silently."
        }
        let alreadyPlaying = isPlaying && activeState == .done
        play(state: .done, freshEvent: true, trigger: .simulated(source: tool.source))
        Persistence.logEvent("simulate", detail: tool.rawValue)
        if let issue = lastError {
            return "Simulated a \(tool.displayName) completion. \(issue)"
        }
        return alreadyPlaying
            ? "Simulated a \(tool.displayName) completion — the music keeps playing, exactly as designed."
            : "Simulated a \(tool.displayName) completion — that's your Done sound. Nothing was recorded."
    }

    /// The specific reason a state's sound can't play as configured (nil when
    /// healthy). This is the warning *before* the runtime ping fallback.
    func soundIssue(for state: AgentSoundState) -> String? {
        let setting = data.config.sound(for: state)
        guard setting.enabled else { return nil }
        switch setting.kind {
        case .builtInPing, .builtInAlarm:
            return nil
        case .localFile:
            guard let path = setting.filePath else { return "No file chosen — Loopa Ping will play instead." }
            return FileManager.default.fileExists(atPath: path) ? nil
                : "\((path as NSString).lastPathComponent) is missing (moved or deleted?) — Loopa Ping will play instead."
        case .localFolderPlaylist:
            guard let folder = setting.folderPath else { return "No folder chosen — Loopa Ping will play instead." }
            guard FileManager.default.fileExists(atPath: folder) else {
                return "The \(setting.folderLabel ?? "playlist") folder is missing — Loopa Ping will play instead."
            }
            return Soundboard.tracks(in: setting).isEmpty
                ? "No audio files in \(setting.folderLabel ?? "the folder") — Loopa Ping will play instead."
                : nil
        case .spotify:
            if setting.providerItem == nil { return "No Spotify track assigned — Loopa Ping will play instead." }
            if SpotifyTokenStore.load() == nil, !SpotifyDesktop.isInstalled {
                return "Spotify isn't connected and the Spotify app isn't installed — Loopa Ping will play instead."
            }
            return nil
        case .appleMusicExperimental, .spotifyFuture:
            return "This source isn't available — Loopa Ping will play instead."
        }
    }

    func clearError() {
        lastError = nil
        lastErrorAction = nil
    }

    /// Executes the recovery step attached to an error banner.
    func perform(_ action: RecoveryAction) {
        switch action {
        case .reconnectSpotify:
            Task { await SpotifyAuthManager.shared.connect() }
        case .openSpotifyApp:
            if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.spotify.client") {
                NSWorkspace.shared.openApplication(at: url, configuration: .init())
            }
        case .openAutomationSettings:
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") {
                NSWorkspace.shared.open(url)
            }
        case .chooseSound(let state):
            openSoundPicker(for: state)
        }
        clearError()
    }

    func togglePlayPause() {
        if isPlaying {
            stopPlayback(reason: "pause")
        } else {
            resumeFromWidget()
        }
    }

    /// Transport toggles apply to the display state's playlist; single
    /// sources always loop, so the buttons only matter for folders.
    var displaySetting: SoundSetting { data.config.sound(for: displayState) }

    func toggleShuffle() {
        updateSound(for: displayState) {
            $0.playlistMode = $0.playlistMode == .shuffle ? .sequential : .shuffle
        }
    }

    func toggleRepeatOne() {
        updateSound(for: displayState) {
            $0.playlistMode = $0.playlistMode == .repeatOne ? .sequential : .repeatOne
        }
    }

    func skip() {
        changeTrack(direction: 1)
    }

    func previousTrack() {
        changeTrack(direction: -1)
    }

    private func changeTrack(direction: Int) {
        let state = displayState
        let setting = data.config.sound(for: state)
        let current = data.session.memory(for: state).trackPath
        let next = direction > 0
            ? Soundboard.nextTrack(setting: setting, current: current)
            : Soundboard.previousTrack(setting: setting, current: current)
        guard let next else { return }
        data.session.setMemory(PlaybackMemory(trackPath: next.path, resumePosition: 0), for: state)
        if isPlaying {
            try? audio.play(url: next, from: 0, volume: data.config.volume)
            loadMetadata(for: next, setting: setting)
        } else {
            try? audio.prime(url: next)
            loadMetadata(for: next, setting: setting)
            objectWillChange.send()
        }
        save()
    }

    /// A track played to its end: count the loop, then play what follows.
    private func trackFinished() {
        guard let state = activeState else { return }
        data.session.loopsCompleted += 1
        data.lifetime.loopsFinished += 1
        Persistence.logEvent("loop", detail: "loops=\(data.session.loopsCompleted)")

        let setting = data.config.sound(for: state)
        let current = data.session.memory(for: state).trackPath ?? audio.loadedURL?.path
        guard let next = Soundboard.trackAfterFinish(setting: setting, current: current)
            ?? SoundLibrary.ensurePing() else { return }
        data.session.setMemory(PlaybackMemory(trackPath: setting.kind == .localFolderPlaylist ? next.path : nil, resumePosition: 0), for: state)
        if next != audio.loadedURL {
            loadMetadata(for: next, setting: setting)
        }
        try? audio.play(url: next, from: 0, volume: data.config.volume)
        save()
    }

    private func primeStoppedPlayer() {
        let setting = data.config.doneSound
        if setting.kind == .spotify, let item = setting.providerItem {
            currentTitle = item.title
            currentArtist = item.artist
            loadArtwork(fromURLString: item.artworkURL)
            return
        }
        let memory = data.session.memory(for: .done)
        if let url = Soundboard.resolve(setting: setting, memory: memory) {
            try? audio.prime(url: url)
            loadMetadata(for: url, setting: setting)
        }
    }

    private func loadMetadata(for url: URL, setting: SoundSetting) {
        switch setting.kind {
        case .builtInPing:
            currentArtwork = nil
            currentTitle = SoundLibrary.pingLabel
            currentArtist = nil
        case .builtInAlarm:
            currentArtwork = nil
            currentTitle = SoundLibrary.alarmLabel
            currentArtist = nil
        default:
            currentTitle = url.lastPathComponent
            currentArtist = nil
            Task { @MainActor [weak self] in
                let metadata = await Artwork.loadMetadata(from: url)
                guard let self, self.audio.loadedURL == url else { return }
                self.currentArtwork = metadata.artworkData.flatMap { NSImage(data: $0) }
                if let title = metadata.title, !title.isEmpty { self.currentTitle = title }
                self.currentArtist = metadata.artist
            }
        }
    }

    private func foldElapsedPlayTime() {
        if let started = playbackStartedAt {
            let elapsed = Date().timeIntervalSince(started)
            data.session.totalPlaySeconds += elapsed
            data.lifetime.victoryNoiseSeconds += elapsed
            playbackStartedAt = nil
        }
    }

    // MARK: - Event handling (the whole point of Loopa)

    @discardableResult
    func handleEvent(type: EventType, event: String, source rawSource: String) -> String {
        let source = EventSource.normalize(rawSource)

        // work_resume is Claude's post-tool / permission-denied signal. It
        // fires once per tool, so it must be cheap: no dedup, and no
        // save/sync/record unless it actually ends an active permission wait.
        // endPermissionWait does the real work (cancel grace, stop Paused
        // through the centralized provider-independent path).
        if type == .workResume {
            let hadWait = pendingPermissionWaits[source] != nil
            endPermissionWait(source: source)
            guard hadWait else { return "No active permission wait for \(source)." }
            data.session.lastTriggerAt = Date()
            save()
            autoSyncIfSignedIn()
            return "Permission wait ended (\(source)) — Paused stopped."
        }

        // Duplicate suppression: the same hook registered twice (user +
        // project settings, say) must not double-count a single event.
        let duplicateKey = "\(type.rawValue)|\(source)|\(event)"
        let now = Date()
        if let last = recentEventKeys[duplicateKey],
           now.timeIntervalSince(last) < Self.duplicateWindowSeconds {
            Persistence.logEvent("duplicate-suppressed", detail: duplicateKey)
            return "Duplicate \(type.rawValue) from \(source) ignored (same event within \(Self.duplicateWindowSeconds)s)."
        }
        recentEventKeys[duplicateKey] = now
        if recentEventKeys.count > 32 {
            recentEventKeys = recentEventKeys.filter { now.timeIntervalSince($0.value) < 60 }
        }

        data.session.lastTriggerAt = now

        if type != .permissionWaitStart {
            endPermissionWait(source: source)
        }

        defer {
            save()
            autoSyncIfSignedIn()
        }

        switch type {
        case .completion:
            return handleCompletion(event: event, source: source)
        case .workStart:
            return handleWorkStart(event: event, source: source)
        case .permissionWaitStart:
            return handlePermissionWaitStart(event: event, source: source)
        case .permissionWaitEnd:
            recordEvent(CompletionEvent(source: source, eventName: event, eventType: .permissionWaitEnd))
            return "Permission wait ended (\(source))."
        case .workEnd:
            recordEvent(CompletionEvent(source: source, eventName: event, eventType: .workEnd))
            agentStatus = .idle
            agentSource = source
            if activeState == .working {
                stopPlayback(reason: "work ended", userInitiated: false)
            }
            return "Work end noted (\(source))."
        case .playbackStart, .playbackStop:
            recordEvent(CompletionEvent(source: source, eventName: event, eventType: type))
            return "Noted."
        case .workResume:
            return "Noted." // handled above, before dedup; unreachable here
        }
    }

    /// PRIMARY permission resolver. Claude's `tool_decision` OTel event fires
    /// the instant the user clicks Allow / No — before a long approved tool
    /// finishes — carrying decision (accept|reject) and session id. Either
    /// decision means the wait ended, so we resolve it (cancel a pending
    /// grace, or stop Paused if it already started) through the same
    /// provider-independent path. Idempotent: a decision with no active wait,
    /// or after the wait already ended, is a harmless no-op.
    ///
    /// Called from the OTel receiver's queue; hops to main.
    func handleToolDecision(_ decision: OTelReceiver.Decision) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            // The wait is keyed by source ("claude"); a decision from any
            // Claude session resolves it. `decision.sessionID` is available
            // for finer correlation, but the permission-start hook doesn't
            // carry a session id, so waits stay source-keyed for now.
            let source = "claude"
            let active = self.pendingPermissionWaits[source] != nil
            // Timestamped receipt trace — metadata only (decision/source/short
            // session id + whether a wait is active). Never prompts, commands,
            // tokens, or paths. This line appearing proves a real
            // tool_decision reached THIS running Loopa process.
            let sid = decision.sessionID.map { String($0.prefix(8)) } ?? "?"
            Persistence.logEvent("otel-decision", detail: "decision=\(decision.decision) source=\(decision.source ?? "?") session=\(sid) activeWait=\(active)")
            guard active else { return } // idempotent no-op: nothing to resolve
            self.endPermissionWait(source: source)
            self.save()
            self.autoSyncIfSignedIn()
        }
    }

    private func handleCompletion(event: String, source: String) -> String {
        data.session.ticketsCompleted += 1
        data.session.completionsBySource[source, default: 0] += 1
        let tickets = data.session.ticketsCompleted
        agentStatus = .done
        agentSource = source

        closePostTicketIdle(reason: "next completion")
        postTicketIdleStartedAt = Date()

        recordEvent(CompletionEvent(source: source, eventName: event, eventType: .completion))
        Persistence.logEvent("completion", detail: "event=\(event) source=\(source) tickets=\(tickets)")
        checkSessionGoal()

        if data.config.doneSound.enabled {
            let wasPlayingDone = isPlaying && activeState == .done
            play(state: .done, freshEvent: true, trigger: .agent(source: source))
            notify("\(displayName(source)) finished. Loopa started.")
            if wasPlayingDone {
                return "Ticket #\(tickets) counted (\(source)). The victory music never stopped."
            }
            return "Ticket #\(tickets) counted (\(source)). Done sound \(doneMemory.resumePosition > 1 ? "resumed" : "started")."
        }
        // Done sound off: an active Working sound ends with the work.
        if activeState == .working {
            stopPlayback(reason: "agent finished", userInitiated: false)
            notify("\(displayName(source)) finished — music off. Your turn.")
            return "Ticket #\(tickets) counted (\(source)). Working sound stopped."
        }
        return "Ticket #\(tickets) counted (\(source)). Done sound is off."
    }

    private func handleWorkStart(event: String, source: String) -> String {
        let idle = closePostTicketIdle(reason: "work started")
        agentStatus = .working
        agentSource = source
        var evt = CompletionEvent(source: source, eventName: event, eventType: .workStart)
        if let idle {
            evt.idleCategory = .postTicketIdle
            evt.idleSeconds = idle
        }
        recordEvent(evt)
        Persistence.logEvent("work-start", detail: "source=\(source)")

        if data.config.workingSound.enabled {
            play(state: .working, freshEvent: true, trigger: .agent(source: source))
            return "Work started (\(source)). Working sound on."
        }
        return "Work started (\(source))."
    }

    private func handlePermissionWaitStart(event: String, source: String) -> String {
        // A re-notification for a permission we're already alarming (Claude
        // can re-emit while it keeps waiting): keep the alarm going, don't
        // restart the track or re-arm the grace.
        if isPlaying, activeState == .paused, pendingPermissionWaits[source] != nil {
            agentStatus = .paused
            agentSource = source
            Persistence.logEvent("permission-wait", detail: "source=\(source) (already alarming)")
            return "Permission wait continues (\(source))."
        }
        endPermissionWait(source: source) // refresh rather than stack
        pendingPermissionWaits[source] = Date()
        data.session.permissionPrompts += 1
        data.lifetime.permissionPrompts += 1
        agentStatus = .paused
        agentSource = source
        recordEvent(CompletionEvent(source: source, eventName: event, eventType: .permissionWaitStart))
        Persistence.logEvent("permission-wait", detail: "source=\(source)")
        notify("\(displayName(source)) is waiting on a permission prompt.")

        // Grace window: Claude emits no "granted" hook, so a fast approval is
        // only seen as the next Claude event. Waiting ~1.5s before starting
        // the alarm means a quick approval plays nothing at all.
        if data.config.pausedSound.enabled {
            schedulePausedGrace(source: source)
            return "Permission wait started (\(source)). Paused sound armed."
        }
        return "Permission wait started (\(source))."
    }

    /// Arm the Paused alarm behind a grace window. It starts only if the
    /// permission is still unresolved after `pausedGraceSeconds`.
    private func schedulePausedGrace(source: String) {
        cancelPausedGrace()
        pausedGraceGeneration += 1
        let generation = pausedGraceGeneration
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            // Every one of these can flip during the 1.5s window; a stale or
            // superseded timer must start nothing.
            guard generation == self.pausedGraceGeneration else { return }   // canceled/superseded
            guard self.pendingPermissionWaits[source] != nil else { return } // resolved during grace
            guard self.data.config.pausedSound.enabled else { return }
            guard !(self.isPlaying && self.activeState == .paused) else { return } // already alarming
            self.play(state: .paused, freshEvent: true, trigger: .agent(source: source))
            Persistence.logEvent("permission-alarm", detail: "source=\(source) (grace elapsed)")
            self.save()
        }
        pausedGraceWorkItem = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.pausedGraceSeconds, execute: work)
    }

    /// Cancel any pending Paused grace so it can never start the alarm later.
    /// Bumping the generation also disarms a callback already past its deadline
    /// but not yet run.
    private func cancelPausedGrace() {
        pausedGraceGeneration += 1
        pausedGraceWorkItem?.cancel()
        pausedGraceWorkItem = nil
    }

    private func endPermissionWait(source: String) {
        guard let start = pendingPermissionWaits.removeValue(forKey: source) else { return }
        let idle = min(Date().timeIntervalSince(start), Self.idleCapSeconds)
        data.session.permissionIdleSeconds += idle
        data.lifetime.permissionIdleSeconds += idle
        recordEvent(CompletionEvent(
            source: source, eventName: "PermissionAnswered", eventType: .permissionWaitEnd,
            idleCategory: .permissionIdle, idleSeconds: idle
        ))
        Persistence.logEvent("permission-idle", detail: "source=\(source) seconds=\(Int(idle))")
        // The permission ended: a pending alarm must not fire, and an already
        // playing one stops — whatever the provider (routed through the
        // centralized stopPlayback, which handles Spotify web/desktop too).
        // `activeState == nil` covers the race where the Paused alarm's Spotify
        // start is still mid-request (isPlaying/activeState not set yet): the
        // stop bumps spotifyStartToken so that in-flight start pauses instead
        // of activating. Done/Working playback (a non-nil, non-paused state) is
        // deliberately left untouched.
        if pendingPermissionWaits.isEmpty {
            cancelPausedGrace()
            if activeState == .paused || activeState == nil {
                stopPlayback(reason: "permission answered", userInitiated: false)
            }
        }
    }

    @discardableResult
    private func closePostTicketIdle(reason: String) -> Double? {
        guard let started = postTicketIdleStartedAt else { return nil }
        postTicketIdleStartedAt = nil
        let idle = min(Date().timeIntervalSince(started), Self.idleCapSeconds)
        data.session.postTicketIdleSeconds += idle
        data.lifetime.postTicketIdleSeconds += idle
        Persistence.logEvent("post-ticket-idle", detail: "seconds=\(Int(idle)) (\(reason))")
        return idle
    }

    private func recordEvent(_ event: CompletionEvent) {
        Persistence.appendEvent(event)
        eventStoreGeneration += 1
    }

    private func displayName(_ source: String) -> String {
        Tool(rawValue: source)?.displayName ?? source.capitalized
    }

    // MARK: - Soundboard configuration

    func updateSound(for state: AgentSoundState, mutate: (inout SoundSetting) -> Void) {
        var setting = data.config.sound(for: state)
        mutate(&setting)
        data.config.setSound(setting, for: state)
        if activeState == state, isPlaying, !setting.enabled {
            stopPlayback(reason: "sound disabled", userInitiated: false)
        }
        Persistence.logEvent("soundboard", detail: "\(state.rawValue)=\(Soundboard.summary(for: setting))")
        save()
    }

    func setSoundKind(_ kind: SoundSourceKind, for state: AgentSoundState) {
        updateSound(for: state) { setting in
            setting.kind = kind
            setting.enabled = true
        }
        data.session.setMemory(PlaybackMemory(), for: state)
        if state == displayState { primeForDisplayState() }
        save()
    }

    func setSoundFile(_ url: URL, for state: AgentSoundState) {
        updateSound(for: state) { setting in
            setting.kind = .localFile
            setting.enabled = true
            setting.filePath = url.path
            setting.fileLabel = url.lastPathComponent
        }
        data.session.setMemory(PlaybackMemory(), for: state)
        if state == displayState { primeForDisplayState() }
        save()
    }

    func setSoundFolder(_ url: URL, for state: AgentSoundState) {
        updateSound(for: state) { setting in
            setting.kind = .localFolderPlaylist
            setting.enabled = true
            setting.folderPath = url.path
            setting.folderLabel = url.lastPathComponent
        }
        data.session.setMemory(PlaybackMemory(), for: state)
        if state == displayState { primeForDisplayState() }
        save()
    }

    private func primeForDisplayState() {
        guard !isPlaying else { return }
        let state = displayState
        let memory = data.session.memory(for: state)
        if let url = Soundboard.resolve(setting: data.config.sound(for: state), memory: memory) {
            try? audio.prime(url: url)
            loadMetadata(for: url, setting: data.config.sound(for: state))
        }
    }

    func completeOnboarding() {
        data.config.onboardingCompleted = true
        save()
    }

    // MARK: - Settings

    func setVolume(_ volume: Double) {
        data.config.volume = min(100, max(0, volume))
        audio.setVolume(data.config.volume)
        if spotifyActive {
            let v = Int(data.config.volume)
            if spotifyWebActive {
                Task { try? await SpotifyWebAPI.shared.setVolume(v) }
            } else {
                // Spotify's own app volume — never the system volume.
                DispatchQueue.global(qos: .utility).async { SpotifyDesktop.setVolume(v) }
            }
        }
        save()
    }

    func setNotifications(_ enabled: Bool) {
        data.config.notificationsEnabled = enabled
        save()
    }

    func setSessionGoal(_ tickets: Int?) {
        data.session.goalTickets = tickets.flatMap { $0 > 0 ? $0 : nil }
        data.session.goalReachedNotified = false
        Persistence.logEvent("goal", detail: tickets.map { "\($0) tickets" } ?? "off")
        save()
    }

    private func checkSessionGoal() {
        guard let goal = data.session.goalTickets,
              data.session.ticketsCompleted >= goal,
              !data.session.goalReachedNotified else { return }
        data.session.goalReachedNotified = true
        notify("Session goal reached: \(goal) tickets. Loopa suggests pretending to stop.")
        Persistence.logEvent("goal-reached", detail: "\(goal) tickets")
    }

    /// Clears stats and timestamps; keeps the soundboard, volume, account,
    /// playback memory, and lifetime totals.
    func resetSession() {
        let keepMemory = data.session.playbackMemory
        data.session = LoopaSession()
        data.session.playbackMemory = keepMemory
        if isPlaying { playbackStartedAt = Date() }
        pendingPermissionWaits = [:]
        cancelPausedGrace()
        postTicketIdleStartedAt = nil
        Persistence.logEvent("session-reset")
        save()
    }

    // MARK: - Tool statuses

    func refreshToolStatuses() {
        var statuses: [Tool: ToolStatus] = [:]
        for tool in Tool.allCases {
            statuses[tool] = tool.detectStatus()
        }
        toolStatuses = statuses

        // Real end-to-end verification: when did each tool's hook actually
        // reach us? Simulated tests are never recorded, so they can't lie here.
        var heard: [Tool: Date] = [:]
        for event in Persistence.loadEvents() {
            guard let tool = Tool(rawValue: event.source) else { continue }
            if (heard[tool] ?? .distantPast) < event.occurredAt { heard[tool] = event.occurredAt }
        }
        toolLastHeard = heard
    }

    // MARK: - Account & sync

    func signInBlocking(server: String, token: String) -> [String: Any] {
        do {
            let username = try SyncClient.validate(serverURL: server, token: token)
            DispatchQueue.main.sync {
                self.data.config.account = AccountInfo(serverURL: server, token: token, username: username)
                self.syncMessage = nil
                self.save()
                Persistence.logEvent("signin", detail: "@\(username)")
            }
            return ["ok": true, "message": "Signed in as @\(username). Completion events will sync.", "username": username]
        } catch {
            return ["ok": false, "message": error.localizedDescription]
        }
    }

    func signOut() {
        data.config.account = nil
        syncMessage = nil
        save()
        Persistence.logEvent("signout")
    }

    func syncNowBlocking() -> [String: Any] {
        let snapshot: (AccountInfo?, [CompletionEvent], LoopaLifetime) = DispatchQueue.main.sync {
            var lifetime = self.data.lifetime
            if let started = self.playbackStartedAt {
                lifetime.victoryNoiseSeconds += Date().timeIntervalSince(started)
            }
            self.isSyncing = true
            return (self.data.config.account, Persistence.loadEvents().filter { $0.syncedAt == nil }, lifetime)
        }
        defer {
            DispatchQueue.main.sync { self.isSyncing = false }
        }
        guard let account = snapshot.0 else {
            return ["ok": false, "message": "Not signed in. Sign in from the popover or `loopa signin --server URL --token TOKEN`."]
        }
        let unsynced = snapshot.1
        do {
            let outcome = try SyncClient.sync(account: account, events: unsynced, lifetime: snapshot.2)
            let message = "Synced as @\(account.username): \(outcome.accepted) new event(s), \(outcome.duplicates) already known."
            DispatchQueue.main.sync {
                self.markEventsSynced(ids: unsynced.map(\.eventId))
                self.syncMessage = message
            }
            Persistence.logEvent("sync", detail: "accepted=\(outcome.accepted) duplicates=\(outcome.duplicates)")
            return ["ok": true, "message": message, "accepted": outcome.accepted, "duplicates": outcome.duplicates]
        } catch {
            let message = "Sync failed: \(error.localizedDescription) Events stay queued locally."
            DispatchQueue.main.sync { self.syncMessage = message }
            return ["ok": false, "message": message]
        }
    }

    private func markEventsSynced(ids: [String]) {
        guard !ids.isEmpty else { return }
        let idSet = Set(ids)
        var events = Persistence.loadEvents()
        let now = Date()
        for i in events.indices where idSet.contains(events[i].eventId) {
            events[i].syncedAt = now
        }
        Persistence.saveEvents(events)
    }

    private func autoSyncIfSignedIn() {
        guard data.config.account != nil, !isSyncing else { return }
        DispatchQueue.global(qos: .utility).async { [weak self] in
            _ = self?.syncNowBlocking()
        }
    }

    /// Sound assignment is configuration: the picker presents as a sheet on
    /// the Settings window's Sounds tab, wherever the request came from.
    func openSoundPicker(for state: AgentSoundState) {
        catalogTarget = state
        showCatalogPicker = true
        openSettings?(.sounds)
    }

    // MARK: - Pending triggers fired while the app was closed

    /// Counts everything hooks recorded while Loopa wasn't running. Called by
    /// AppDelegate after the IPC socket is live (and again on wake); safe to
    /// call repeatedly — the pending file is cleared before processing.
    func applyPendingTriggers() {
        let pending = Persistence.loadPendingTriggers()
        guard !pending.isEmpty else { return }
        Persistence.clearPendingTriggers()
        var skipped = 0
        var completions: [Persistence.PendingTrigger] = []
        for trigger in pending {
            guard let type = EventType.parse(trigger.type) else {
                skipped += 1 // malformed type: never guess it into a ticket
                continue
            }
            let source = EventSource.normalize(trigger.source)
            switch type {
            case .completion:
                data.session.ticketsCompleted += 1
                data.session.completionsBySource[source, default: 0] += 1
                completions.append(trigger)
                recordEvent(CompletionEvent(source: source, eventName: trigger.event, eventType: .completion, occurredAt: trigger.at))
            default:
                recordEvent(CompletionEvent(source: source, eventName: trigger.event, eventType: type, occurredAt: trigger.at))
            }
        }
        data.session.lastTriggerAt = Date()
        Persistence.logEvent("pending-applied", detail: "\(pending.count - skipped) trigger(s) arrived while Loopa was closed\(skipped > 0 ? ", \(skipped) malformed skipped" : "")")
        // Only a *recent* completion starts music — everything older still
        // counts, but a victory song for a days-old ticket is just confusing.
        if let latest = completions.map(\.at).max(),
           Date().timeIntervalSince(latest) < Self.pendingPlaybackWindowSeconds,
           data.config.doneSound.enabled, !isPlaying {
            agentStatus = .done
            let source = EventSource.normalize(completions.last?.source)
            agentSource = source
            play(state: .done, trigger: .agent(source: source))
            postTicketIdleStartedAt = Date()
        }
        save()
        autoSyncIfSignedIn()
    }

    /// Sleep/wake hygiene: hooks may have missed the socket around the sleep
    /// boundary, and tool configs can change while the lid was closed.
    func handleWake() {
        applyPendingTriggers()
        refreshToolStatuses()
    }

    /// The IPC socket failed to start: hooks can't reach this process. There
    /// is no in-app fix, so say exactly that instead of failing silently.
    func reportIPCFailure() {
        ipcAvailable = false
        lastError = "Loopa's event channel couldn't start, so agent hooks can't reach the app. Quit Loopa fully and reopen it."
        lastErrorAction = nil
        Persistence.logEvent("error", detail: "IPC socket failed to start")
    }

    // MARK: - IPC (called on the socket queue)

    func handleIPC(_ request: [String: Any]) -> [String: Any] {
        let command = request["command"] as? String ?? ""
        switch command {
        case "sync":
            return syncNowBlocking()
        case "signin":
            guard let server = request["server"] as? String, let token = request["token"] as? String else {
                return ["ok": false, "message": "Missing server or token."]
            }
            return signInBlocking(server: server, token: token)
        default:
            return DispatchQueue.main.sync { self.handleIPCOnMain(command, request) }
        }
    }

    private func handleIPCOnMain(_ command: String, _ request: [String: Any]) -> [String: Any] {
        switch command {
        case "ping":
            return ["ok": true, "message": "pong"]
        case "reveal":
            onReveal?()
            return ["ok": true, "message": "Loopa is already running — its menu just opened at the menu-bar music note."]
        case "trigger":
            let event = request["event"] as? String ?? "Stop"
            let source = request["source"] as? String ?? EventSource.defaultSource(forEvent: event)
            guard let type = EventType.parse(request["type"] as? String) else {
                return ["ok": false, "message": "Unknown event type '\(request["type"] as? String ?? "")' — nothing was counted."]
            }
            let message = handleEvent(type: type, event: event, source: source)
            return ["ok": true, "message": message, "tickets": data.session.ticketsCompleted]
        case "stop":
            let wasPlaying = isPlaying
            // Always route through stopPlayback: even with nothing playing yet,
            // it disarms a pending Paused grace so Stop is authoritative.
            stopPlayback(reason: "cli")
            return ["ok": true, "message": wasPlaying
                ? "Stopped. Resume position saved at \(Format.duration(doneMemory.resumePosition))."
                : "Nothing is playing."]
        case "skip":
            skip()
            return ["ok": true, "message": "Skipped to: \(currentSoundTitle)"]
        case "preview":
            let state = AgentSoundState(rawValue: request["state"] as? String ?? "") ?? .done
            previewSound(state)
            return ["ok": true, "message": "Previewing the \(state.label) sound: \(currentSoundTitle)"]
        case "volume":
            guard let value = request["value"] as? Double else {
                return ["ok": false, "message": "Missing volume value."]
            }
            setVolume(value)
            return ["ok": true, "message": "Volume set to \(Int(data.config.volume))."]
        case "mode":
            // v0.4 compat: modes map onto soundboard toggles.
            switch request["mode"] as? String {
            case "completion":
                updateSound(for: .done) { $0.enabled = true }
                updateSound(for: .working) { $0.enabled = false }
                return ["ok": true, "message": "Done sound on, Working sound off. (Modes are now the per-state soundboard.)"]
            case "reverse":
                updateSound(for: .working) { $0.enabled = true }
                return ["ok": true, "message": "Working sound on. (Modes are now the per-state soundboard.)"]
            case "permissionAlarm":
                updateSound(for: .paused) { $0.enabled = true }
                return ["ok": true, "message": "Paused sound on. (Modes are now the per-state soundboard.)"]
            default:
                return ["ok": false, "message": "Unknown mode. The soundboard replaced modes — configure Done/Paused/Working sounds instead."]
            }
        case "goal":
            if let value = request["value"] as? Double, value > 0 {
                setSessionGoal(Int(value))
                return ["ok": true, "message": "Session goal: \(Int(value)) tickets (\(data.session.ticketsCompleted) so far)."]
            }
            setSessionGoal(nil)
            return ["ok": true, "message": "Session goal cleared."]
        case "signout":
            signOut()
            return ["ok": true, "message": "Signed out. Loopa keeps working locally."]
        case "status":
            return statusPayload()
        default:
            return ["ok": false, "message": "Unknown command."]
        }
    }

    func statusPayload() -> [String: Any] {
        var payload: [String: Any] = [
            "ok": true,
            "running": true,
            "state": stateLabel,
            "agentState": agentStatus.rawValue,
            "sound": currentSoundTitle,
            "doneSound": Soundboard.summary(for: data.config.doneSound),
            "pausedSound": Soundboard.summary(for: data.config.pausedSound),
            "workingSound": Soundboard.summary(for: data.config.workingSound),
            "tickets": data.session.ticketsCompleted,
            "loops": data.session.loopsCompleted,
            "playSeconds": displayedPlaySeconds,
            "permissionIdleSeconds": displayedPermissionIdle,
            "postTicketIdleSeconds": displayedPostTicketIdle,
            "permissionPrompts": data.session.permissionPrompts,
            "volume": data.config.volume,
            "resumePosition": doneMemory.resumePosition,
            "sessionStartedAt": ISO8601DateFormatter().string(from: data.session.sessionStartedAt),
            "bySource": data.session.completionsBySource,
            "unsynced": unsyncedEventCount,
        ]
        if let goal = data.session.goalTickets {
            payload["goalTickets"] = goal
        }
        if let account = data.config.account {
            payload["account"] = ["username": account.username, "server": account.serverURL]
        }
        var hooks: [String: String] = [:]
        for tool in Tool.allCases {
            hooks[tool.rawValue] = tool.detectStatus().label
        }
        payload["hookStatus"] = hooks
        return payload
    }

    // MARK: - Lifecycle

    func prepareForTermination() {
        for source in Array(pendingPermissionWaits.keys) {
            endPermissionWait(source: source)
        }
        closePostTicketIdle(reason: "app quit")
        if isPlaying {
            saveActiveMemory()
            foldElapsedPlayTime()
            data.session.lastStopAt = Date()
        }
        save()
        Persistence.logEvent("quit")
    }

    // MARK: - Internals

    private func startTicker() {
        stopTicker()
        // Common run-loop modes on purpose: default-mode timers pause during
        // menu tracking, and the status menu's player must keep its position
        // and Spotify polling honest while the menu is open.
        let timer = Timer(timeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.objectWillChange.send()
            if self.spotifyActive { self.pollSpotify() }
            self.ticksSinceSave += 1
            if self.ticksSinceSave >= 30 {
                self.ticksSinceSave = 0
                self.checkpoint()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        ticker = timer
    }

    private func stopTicker() {
        ticker?.invalidate()
        ticker = nil
        ticksSinceSave = 0
    }

    private func checkpoint() {
        guard playbackStartedAt != nil else { return }
        foldElapsedPlayTime()
        playbackStartedAt = Date()
        saveActiveMemory()
        save()
    }

    private func notify(_ body: String) {
        guard data.config.notificationsEnabled else { return }
        Notifier.show(title: "Loopa", body: body)
    }

    private func save() {
        Persistence.save(data)
    }
}
