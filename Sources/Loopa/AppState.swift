import AppKit
import Combine

/// Single source of truth while the app is running. State mutations happen on
/// the main queue; blocking network work (sync/sign-in) runs off-main and
/// marshals state access through `DispatchQueue.main.sync`.
final class AppState: NSObject, ObservableObject {
    @Published var data: LoopaData
    @Published var isPlaying = false
    @Published var lastError: String?
    @Published var syncMessage: String?
    @Published var isSyncing = false
    @Published var toolStatuses: [Tool: ToolStatus] = [:]
    @Published var currentArtwork: NSImage?

    private let audio = AudioController()
    private var playbackStartedAt: Date?
    // Unlike playbackStartedAt (reset by the 30s checkpoint), this marks the
    // whole play segment so playback_stop events carry a true duration.
    private var playbackSegmentStartedAt: Date?
    private var ticker: Timer?
    private var ticksSinceSave = 0

    // Idle tracking (in-memory; folded into stats when a window closes).
    private var pendingPermissionWaits: [String: Date] = [:]
    private var postTicketIdleStartedAt: Date?
    private var alarmActive = false
    private static let idleCapSeconds: Double = 4 * 3600 // sanity cap on any one idle window

    override init() {
        Persistence.ensureDirectory()
        data = Persistence.loadData()
        super.init()
        audio.onTrackFinished = { [weak self] in self?.trackFinished() }
        primeCurrentSound()
        applyPendingTriggers()
    }

    // MARK: - Display helpers

    var stateLabel: String {
        if isPlaying { return alarmActive ? "Alarm" : "Playing" }
        if resolveSoundURL() == nil { return "No sound" }
        return data.session.savedResumePosition > 1 ? "Paused" : "Ready"
    }

    var currentSoundLabel: String {
        switch data.config.soundSource {
        case .builtInPing:
            return SoundLibrary.pingLabel
        case .localFile:
            return data.config.selectedSongLabel ?? "No file chosen"
        case .localFolderPlaylist:
            if let track = data.session.currentTrackPath {
                return (track as NSString).lastPathComponent
            }
            return data.config.folderLabel ?? "No folder chosen"
        case .appleMusicExperimental, .spotifyFuture:
            return "Unavailable"
        }
    }

    var soundSubtitle: String {
        switch data.config.soundSource {
        case .builtInPing:
            return "Built-in sound"
        case .localFile:
            if let path = data.config.selectedSongPath, !FileManager.default.fileExists(atPath: path) {
                return "File is missing — pick another or switch sources."
            }
            return "Local file"
        case .localFolderPlaylist:
            let count = playlistTracks().count
            let name = data.config.folderLabel ?? "folder"
            return "\(name) · \(count) track\(count == 1 ? "" : "s") · \(data.config.playlistMode.label)"
        case .appleMusicExperimental, .spotifyFuture:
            return "Not available yet."
        }
    }

    /// Persisted total plus the currently running playback segment.
    var displayedPlaySeconds: Double {
        var total = data.session.totalPlaySeconds
        if let started = playbackStartedAt {
            total += Date().timeIntervalSince(started)
        }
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

    // MARK: - Scrubber

    var playbackPosition: Double {
        isPlaying ? audio.currentTime : data.session.savedResumePosition
    }

    var playbackDuration: Double { audio.duration }

    func seek(to position: Double) {
        audio.seek(to: position)
        if !isPlaying {
            data.session.savedResumePosition = position
            save()
        }
        objectWillChange.send()
    }

    // MARK: - Sound resolution & playlists

    private static let audioExtensions: Set<String> = ["mp3", "m4a", "aac", "wav", "aiff", "aif", "flac", "caf"]

    func playlistTracks() -> [URL] {
        guard let folder = data.config.folderPath else { return [] }
        let url = URL(fileURLWithPath: folder)
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else { return [] }
        return names
            .filter { Self.audioExtensions.contains(($0 as NSString).pathExtension.lowercased()) }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { url.appendingPathComponent($0) }
    }

    func resolveSoundURL() -> URL? {
        switch data.config.soundSource {
        case .builtInPing:
            return SoundLibrary.ensurePing()
        case .localFile:
            guard let path = data.config.selectedSongPath,
                  FileManager.default.fileExists(atPath: path) else { return nil }
            return URL(fileURLWithPath: path)
        case .localFolderPlaylist:
            let tracks = playlistTracks()
            guard !tracks.isEmpty else { return nil }
            if let current = data.session.currentTrackPath,
               tracks.contains(where: { $0.path == current }) {
                return URL(fileURLWithPath: current)
            }
            let pick = data.config.playlistMode == .shuffle ? tracks.randomElement()! : tracks[0]
            data.session.currentTrackPath = pick.path
            return pick
        case .appleMusicExperimental, .spotifyFuture:
            return nil
        }
    }

    private func nextPlaylistTrack() -> URL? {
        let tracks = playlistTracks()
        guard !tracks.isEmpty else { return nil }
        let currentIndex = data.session.currentTrackPath.flatMap { current in
            tracks.firstIndex { $0.path == current }
        }
        switch data.config.playlistMode {
        case .repeatOne:
            return currentIndex.map { tracks[$0] } ?? tracks[0]
        case .sequential:
            guard let i = currentIndex else { return tracks[0] }
            return tracks[(i + 1) % tracks.count]
        case .shuffle:
            if tracks.count == 1 { return tracks[0] }
            var pick = tracks.randomElement()!
            while pick.path == data.session.currentTrackPath, tracks.count > 1 {
                pick = tracks.randomElement()!
            }
            return pick
        }
    }

    private func primeCurrentSound() {
        guard let url = resolveSoundURL() else { return }
        try? audio.prime(url: url)
        loadArtwork(for: url)
    }

    private func loadArtwork(for url: URL) {
        if data.config.soundSource == .builtInPing {
            currentArtwork = nil // UI draws the Loopa Ping placeholder
            return
        }
        Task { @MainActor [weak self] in
            let data = await Artwork.loadData(from: url)
            self?.currentArtwork = data.flatMap { NSImage(data: $0) }
        }
    }

    // MARK: - Event handling (the whole point of Loopa)

    /// Every agent signal flows through here. Completions always count a
    /// ticket; what the music does depends on the playback mode.
    @discardableResult
    func handleEvent(type: EventType, event: String, source rawSource: String) -> String {
        let source = EventSource.normalize(rawSource)
        data.session.lastTriggerAt = Date()

        // Any non-permission event from a source means it's no longer waiting.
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
            // Explicit end (rare; usually inferred from the next event).
            recordEvent(CompletionEvent(source: source, eventName: event, eventType: .permissionWaitEnd))
            return "Permission wait ended (\(source))."
        case .workEnd:
            recordEvent(CompletionEvent(source: source, eventName: event, eventType: .workEnd))
            if data.config.playbackMode == .reverse, isPlaying {
                stopPlayback(reason: "work ended (reverse mode)", userInitiated: false)
            }
            return "Work end noted (\(source))."
        case .playbackStart, .playbackStop:
            recordEvent(CompletionEvent(source: source, eventName: event, eventType: type))
            return "Noted."
        }
    }

    private func handleCompletion(event: String, source: String) -> String {
        data.session.ticketsCompleted += 1
        data.session.completionsBySource[source, default: 0] += 1
        let tickets = data.session.ticketsCompleted

        // A completion closes any previous unacknowledged window and opens a new one.
        closePostTicketIdle(reason: "next completion")
        postTicketIdleStartedAt = Date()

        recordEvent(CompletionEvent(source: source, eventName: event, eventType: .completion))
        Persistence.logEvent("completion", detail: "event=\(event) source=\(source) tickets=\(tickets)")
        checkSessionGoal()

        switch data.config.playbackMode {
        case .completion:
            if isPlaying {
                return "Ticket #\(tickets) counted (\(source)). The victory music never stopped."
            }
            return startVictoryPlayback(tickets: tickets, source: source)
        case .reverse:
            if isPlaying {
                stopPlayback(reason: "agent finished (reverse mode)", userInitiated: false)
                notify("\(displayName(source)) finished — music off. Your turn.")
                return "Ticket #\(tickets) counted (\(source)). Reverse mode: music stopped."
            }
            return "Ticket #\(tickets) counted (\(source)). Reverse mode: staying quiet."
        case .permissionAlarm:
            // endPermissionWait above already silenced the alarm if it was ringing.
            return "Ticket #\(tickets) counted (\(source)). Permission-alarm mode: staying quiet."
        }
    }

    private func startVictoryPlayback(tickets: Int, source: String) -> String {
        guard let url = resolveVictoryTrack() else {
            let problem = data.config.soundSource == .localFile
                ? "the selected sound file is missing"
                : "no playable sound is available"
            lastError = "Ticket counted, but \(problem)."
            notify("A \(source) run finished — but \(problem). Open Loopa to fix the sound.")
            return "Ticket #\(tickets) counted (\(source)), but \(problem). Open Loopa to fix it."
        }
        do {
            let resumed = data.session.savedResumePosition > 1
            try startPlayback(url: url, from: data.session.savedResumePosition)
            notify("\(displayName(source)) finished. Loopa started.")
            return "Ticket #\(tickets) counted (\(source)). Victory music \(resumed ? "resumed" : "started")."
        } catch {
            lastError = "Playback failed: \(error.localizedDescription)"
            Persistence.logEvent("error", detail: lastError)
            return "Ticket #\(tickets) counted (\(source)), but playback failed: \(error.localizedDescription)"
        }
    }

    /// The track a fresh trigger should play. "New track per ticket" picks a
    /// fresh playlist track instead of resuming the previous one.
    private func resolveVictoryTrack() -> URL? {
        if data.config.soundSource == .localFolderPlaylist, data.config.newTrackPerTicket,
           let next = nextPlaylistTrack() {
            setCurrentTrack(next)
            return next
        }
        return resolveSoundURL()
    }

    private func handleWorkStart(event: String, source: String) -> String {
        let idle = closePostTicketIdle(reason: "work started")
        var evt = CompletionEvent(source: source, eventName: event, eventType: .workStart)
        if let idle {
            evt.idleCategory = .postTicketIdle
            evt.idleSeconds = idle
        }
        recordEvent(evt)
        Persistence.logEvent("work-start", detail: "source=\(source)")

        if data.config.playbackMode == .reverse, !isPlaying, let url = resolveSoundURL() {
            try? startPlayback(url: url, from: data.session.savedResumePosition)
            return "Work started (\(source)). Reverse mode: music on while the agent runs."
        }
        return "Work started (\(source))."
    }

    private func handlePermissionWaitStart(event: String, source: String) -> String {
        // Refresh rather than stack if a wait was already open for this source.
        endPermissionWait(source: source)
        pendingPermissionWaits[source] = Date()
        data.session.permissionPrompts += 1
        data.lifetime.permissionPrompts += 1
        recordEvent(CompletionEvent(source: source, eventName: event, eventType: .permissionWaitStart))
        Persistence.logEvent("permission-wait", detail: "source=\(source)")

        if data.config.playbackMode == .permissionAlarm, !isPlaying, let url = resolveSoundURL() {
            try? startPlayback(url: url, from: 0)
            alarmActive = true
            notify("\(displayName(source)) is waiting on a permission prompt.")
            return "Permission wait started (\(source)). Alarm on."
        }
        notify("\(displayName(source)) is waiting on a permission prompt.")
        return "Permission wait started (\(source))."
    }

    /// Closes an open permission window for a source; the duration is an
    /// estimate (measured to the next signal from that source).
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
        if alarmActive, pendingPermissionWaits.isEmpty {
            stopPlayback(reason: "permission answered", userInitiated: false)
        }
    }

    /// Returns the closed window's length, if one was open.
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
    }

    private func displayName(_ source: String) -> String {
        Tool(rawValue: source)?.displayName ?? source.capitalized
    }

    // MARK: - Playback

    private func startPlayback(url: URL, from position: Double) throws {
        try audio.play(url: url, from: position, volume: data.config.volume)
        isPlaying = true
        lastError = nil
        playbackStartedAt = Date()
        playbackSegmentStartedAt = Date()
        if audio.loadedURL != url || currentArtwork == nil {
            loadArtwork(for: url)
        }
        startTicker()
    }

    func resumeFromWidget() {
        guard !isPlaying, let url = resolveSoundURL() else { return }
        do {
            try startPlayback(url: url, from: data.session.savedResumePosition)
            Persistence.logEvent("resume", detail: "from widget")
        } catch {
            lastError = "Couldn't play: \(error.localizedDescription)"
            Persistence.logEvent("error", detail: lastError)
        }
        save()
    }

    func stopPlayback(reason: String, userInitiated: Bool = true) {
        guard isPlaying else { return }
        data.session.savedResumePosition = audio.currentTime
        audio.pause()
        let segmentSeconds = playbackSegmentStartedAt.map { Date().timeIntervalSince($0) }
        playbackSegmentStartedAt = nil
        foldElapsedPlayTime()
        isPlaying = false
        alarmActive = false
        data.session.lastStopAt = Date()
        stopTicker()

        // A user hitting stop is the "I noticed the agent finished" signal.
        // durationSeconds carries this playback segment's length so the
        // website can compute per-week victory noise from events.
        var evt = CompletionEvent(source: "manual", eventName: reason, eventType: .playbackStop,
                                  durationSeconds: segmentSeconds)
        if userInitiated, let idle = closePostTicketIdle(reason: "user stopped music") {
            evt.idleCategory = .postTicketIdle
            evt.idleSeconds = idle
        }
        recordEvent(evt)
        Persistence.logEvent("stop", detail: reason)
        save()
    }

    /// A track played to its end: count the loop, then decide what's next
    /// based on the sound source and playlist mode.
    private func trackFinished() {
        data.session.loopsCompleted += 1
        data.lifetime.loopsFinished += 1
        Persistence.logEvent("loop", detail: "loops=\(data.session.loopsCompleted)")

        let next: URL?
        switch data.config.soundSource {
        case .localFolderPlaylist:
            next = nextPlaylistTrack()
        default:
            next = audio.loadedURL ?? resolveSoundURL()
        }
        if let next {
            if next.path != data.session.currentTrackPath, data.config.soundSource == .localFolderPlaylist {
                setCurrentTrack(next)
            }
            try? audio.play(url: next, from: 0, volume: data.config.volume)
        }
        save()
    }

    private func setCurrentTrack(_ url: URL) {
        data.session.currentTrackPath = url.path
        data.session.savedResumePosition = 0
        loadArtwork(for: url)
    }

    private func foldElapsedPlayTime() {
        if let started = playbackStartedAt {
            let elapsed = Date().timeIntervalSince(started)
            data.session.totalPlaySeconds += elapsed
            data.lifetime.victoryNoiseSeconds += elapsed
            playbackStartedAt = nil
        }
    }

    // MARK: - Settings

    func setVolume(_ volume: Double) {
        data.config.volume = min(100, max(0, volume))
        audio.setVolume(data.config.volume)
        save()
    }

    func setNotifications(_ enabled: Bool) {
        data.config.notificationsEnabled = enabled
        save()
    }

    func setPlaybackMode(_ mode: PlaybackMode) {
        data.config.playbackMode = mode
        // Mode changes shouldn't leave an alarm ringing.
        if alarmActive, mode != .permissionAlarm {
            stopPlayback(reason: "mode changed", userInitiated: false)
        }
        Persistence.logEvent("mode", detail: mode.rawValue)
        save()
    }

    func setPlaylistMode(_ mode: PlaylistMode) {
        data.config.playlistMode = mode
        save()
    }

    func setNewTrackPerTicket(_ enabled: Bool) {
        data.config.newTrackPerTicket = enabled
        save()
    }

    /// Optional session ritual: "Goal: 5 tickets". Cleared by Reset session.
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

    func selectSoundSource(_ kind: SoundSourceKind) {
        guard kind == .builtInPing || kind == .localFile || kind == .localFolderPlaylist else { return }
        if isPlaying { stopPlayback(reason: "changing sound", userInitiated: false) }
        data.config.soundSource = kind
        data.session.savedResumePosition = 0
        if kind != .localFolderPlaylist { data.session.currentTrackPath = nil }
        lastError = nil
        audio.unload()
        currentArtwork = nil
        primeCurrentSound()
        Persistence.logEvent("sound-source", detail: kind.rawValue)
        save()
    }

    func selectSong(url: URL) {
        if isPlaying { stopPlayback(reason: "changing sound", userInitiated: false) }
        data.config.soundSource = .localFile
        data.config.selectedSongPath = url.path
        data.config.selectedSongLabel = url.lastPathComponent
        data.session.savedResumePosition = 0
        data.session.currentTrackPath = nil
        lastError = nil
        audio.unload()
        primeCurrentSound()
        Persistence.logEvent("song-selected", detail: url.lastPathComponent)
        save()
    }

    func selectFolder(url: URL) {
        if isPlaying { stopPlayback(reason: "changing sound", userInitiated: false) }
        data.config.soundSource = .localFolderPlaylist
        data.config.folderPath = url.path
        data.config.folderLabel = url.lastPathComponent
        data.session.currentTrackPath = nil
        data.session.savedResumePosition = 0
        lastError = nil
        audio.unload()
        currentArtwork = nil
        primeCurrentSound()
        Persistence.logEvent("folder-selected", detail: url.lastPathComponent)
        save()
    }

    /// Clears stats and timestamps; keeps sound choice, resume position,
    /// volume, account, mode, and lifetime totals.
    func resetSession() {
        let keepPosition = data.session.savedResumePosition
        let keepTrack = data.session.currentTrackPath
        data.session = LoopaSession()
        data.session.savedResumePosition = keepPosition
        data.session.currentTrackPath = keepTrack
        if isPlaying { playbackStartedAt = Date() }
        pendingPermissionWaits = [:]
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
    }

    // MARK: - Account & sync

    /// Blocking; call off-main. Validates against the server, then persists.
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

    /// Blocking; call off-main (socket queue, CLI, or a background dispatch).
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

    // MARK: - Pending triggers fired while the app was closed

    private func applyPendingTriggers() {
        let pending = Persistence.loadPendingTriggers()
        guard !pending.isEmpty else { return }
        Persistence.clearPendingTriggers()
        for trigger in pending {
            let type = EventType.normalize(trigger.type)
            let source = EventSource.normalize(trigger.source)
            switch type {
            case .completion:
                data.session.ticketsCompleted += 1
                data.session.completionsBySource[source, default: 0] += 1
                recordEvent(CompletionEvent(source: source, eventName: trigger.event, eventType: .completion, occurredAt: trigger.at))
            default:
                // Idle timers for signals that fired while Loopa was closed
                // would be pure fiction — record the event, skip the estimate.
                recordEvent(CompletionEvent(source: source, eventName: trigger.event, eventType: type, occurredAt: trigger.at))
            }
        }
        data.session.lastTriggerAt = Date()
        Persistence.logEvent("pending-applied", detail: "\(pending.count) trigger(s) arrived while Loopa was closed")
        let completions = pending.filter { EventType.normalize($0.type) == .completion }
        if !completions.isEmpty, data.config.playbackMode == .completion, !isPlaying, let url = resolveSoundURL() {
            try? startPlayback(url: url, from: data.session.savedResumePosition)
            postTicketIdleStartedAt = Date()
        }
        save()
        autoSyncIfSignedIn()
    }

    // MARK: - IPC (called on the socket queue)

    func handleIPC(_ request: [String: Any]) -> [String: Any] {
        let command = request["command"] as? String ?? ""
        // Blocking network commands stay off the main queue.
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
        case "trigger":
            let event = request["event"] as? String ?? "Stop"
            let source = request["source"] as? String ?? EventSource.defaultSource(forEvent: event)
            let type = EventType.normalize(request["type"] as? String)
            let message = handleEvent(type: type, event: event, source: source)
            return ["ok": true, "message": message, "tickets": data.session.ticketsCompleted]
        case "stop":
            if isPlaying {
                stopPlayback(reason: "cli")
                return ["ok": true, "message": "Stopped. Resume position saved at \(Format.duration(data.session.savedResumePosition))."]
            }
            return ["ok": true, "message": "Nothing is playing."]
        case "volume":
            guard let value = request["value"] as? Double else {
                return ["ok": false, "message": "Missing volume value."]
            }
            setVolume(value)
            return ["ok": true, "message": "Volume set to \(Int(data.config.volume))."]
        case "mode":
            guard let raw = request["mode"] as? String, let mode = PlaybackMode(rawValue: raw) else {
                return ["ok": false, "message": "Unknown mode. Expected: completion, reverse, permissionAlarm."]
            }
            setPlaybackMode(mode)
            return ["ok": true, "message": "Playback mode: \(mode.label). \(mode.supportNote)"]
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
            "sound": currentSoundLabel,
            "soundSource": data.config.soundSource.rawValue,
            "playbackMode": data.config.playbackMode.rawValue,
            "tickets": data.session.ticketsCompleted,
            "loops": data.session.loopsCompleted,
            "playSeconds": displayedPlaySeconds,
            "permissionIdleSeconds": displayedPermissionIdle,
            "postTicketIdleSeconds": displayedPostTicketIdle,
            "permissionPrompts": data.session.permissionPrompts,
            "volume": data.config.volume,
            "resumePosition": data.session.savedResumePosition,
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
        // Close open idle windows honestly rather than losing them.
        for source in Array(pendingPermissionWaits.keys) {
            endPermissionWait(source: source)
        }
        closePostTicketIdle(reason: "app quit")
        if isPlaying {
            data.session.savedResumePosition = audio.currentTime
            foldElapsedPlayTime()
            data.session.lastStopAt = Date()
        }
        save()
        Persistence.logEvent("quit")
    }

    // MARK: - Internals

    private func startTicker() {
        stopTicker()
        ticker = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
            guard let self else { return }
            self.objectWillChange.send()
            self.ticksSinceSave += 1
            if self.ticksSinceSave >= 30 {
                self.ticksSinceSave = 0
                self.checkpoint()
            }
        }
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
        data.session.savedResumePosition = audio.currentTime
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
