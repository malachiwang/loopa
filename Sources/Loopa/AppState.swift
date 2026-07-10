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

    private let audio = AudioController()
    private var playbackStartedAt: Date?
    private var ticker: Timer?
    private var ticksSinceSave = 0

    override init() {
        Persistence.ensureDirectory()
        data = Persistence.loadData()
        super.init()
        audio.onLoopFinished = { [weak self] in self?.loopFinished() }
        applyPendingTriggers()
    }

    // MARK: - Display helpers

    var stateLabel: String {
        if isPlaying { return "Playing" }
        if resolveSoundURL() == nil { return "No sound" }
        return data.session.savedResumePosition > 1 ? "Paused" : "Ready"
    }

    var currentSoundLabel: String {
        switch data.config.soundSource {
        case .builtInPing:
            return SoundLibrary.pingLabel
        case .localFile:
            return data.config.selectedSongLabel ?? "No file chosen"
        case .appleMusicExperimental, .spotifyFuture:
            return "Unavailable"
        }
    }

    var soundSubtitle: String {
        switch data.config.soundSource {
        case .builtInPing:
            return "Default built-in sound. Change it anytime."
        case .localFile:
            if let path = data.config.selectedSongPath, !FileManager.default.fileExists(atPath: path) {
                return "File is missing — pick another or switch to the built-in ping."
            }
            return "Custom local file."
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

    var topSource: (source: String, count: Int)? {
        data.session.completionsBySource.max { $0.value < $1.value }.map { ($0.key, $0.value) }
    }

    var unsyncedEventCount: Int {
        Persistence.loadEvents().filter { $0.syncedAt == nil }.count
    }

    // MARK: - Sound resolution

    func resolveSoundURL() -> URL? {
        switch data.config.soundSource {
        case .builtInPing:
            return SoundLibrary.ensurePing()
        case .localFile:
            guard let path = data.config.selectedSongPath,
                  FileManager.default.fileExists(atPath: path) else { return nil }
            return URL(fileURLWithPath: path)
        case .appleMusicExperimental, .spotifyFuture:
            return nil
        }
    }

    // MARK: - Trigger (the whole point of Loopa)

    /// A completion trigger always counts a ticket. If music is already
    /// playing it just keeps going; otherwise playback resumes from the
    /// saved position.
    @discardableResult
    func handleTrigger(event: String, source rawSource: String) -> String {
        let source = EventSource.normalize(rawSource)
        data.session.ticketsCompleted += 1
        data.session.completionsBySource[source, default: 0] += 1
        data.session.lastTriggerAt = Date()
        let tickets = data.session.ticketsCompleted
        Persistence.appendEvent(CompletionEvent(source: source, eventName: event))
        Persistence.logEvent("trigger", detail: "event=\(event) source=\(source) tickets=\(tickets)")
        defer {
            save()
            autoSyncIfSignedIn()
        }

        if isPlaying {
            return "Ticket #\(tickets) counted (\(source)). The victory music never stopped."
        }

        guard let url = resolveSoundURL() else {
            let problem: String
            if data.config.soundSource == .localFile {
                problem = "the selected sound file is missing"
            } else {
                problem = "no playable sound is available"
            }
            lastError = "Ticket counted, but \(problem)."
            notify("A \(source) run finished — but \(problem). Open Loopa to fix the sound.")
            return "Ticket #\(tickets) counted (\(source)), but \(problem). Open Loopa to fix it."
        }

        do {
            let resumed = data.session.savedResumePosition > 1
            try startPlayback(url: url, from: data.session.savedResumePosition)
            notify(notificationBody(for: source))
            return "Ticket #\(tickets) counted (\(source)). Victory music \(resumed ? "resumed" : "started")."
        } catch {
            lastError = "Playback failed: \(error.localizedDescription)"
            Persistence.logEvent("error", detail: lastError)
            return "Ticket #\(tickets) counted (\(source)), but playback failed: \(error.localizedDescription)"
        }
    }

    private func notificationBody(for source: String) -> String {
        switch source {
        case "claude": return "Claude Code finished. Loopa started."
        case "codex": return "Codex finished a turn. Loopa started."
        case "gemini": return "Gemini CLI finished. Loopa started."
        case "grok": return "Grok finished. Loopa started."
        default: return "A run finished. Loopa started."
        }
    }

    // MARK: - Playback

    private func startPlayback(url: URL, from position: Double) throws {
        try audio.play(url: url, from: position, volume: data.config.volume)
        isPlaying = true
        lastError = nil
        playbackStartedAt = Date()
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

    func stopPlayback(reason: String) {
        guard isPlaying else { return }
        data.session.savedResumePosition = audio.currentTime
        audio.pause()
        foldElapsedPlayTime()
        isPlaying = false
        data.session.lastStopAt = Date()
        stopTicker()
        Persistence.logEvent("stop", detail: reason)
        save()
    }

    private func loopFinished() {
        data.session.loopsCompleted += 1
        data.lifetime.loopsFinished += 1
        Persistence.logEvent("loop", detail: "loops=\(data.session.loopsCompleted)")
        save()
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

    /// Only builtInPing and localFile are selectable in v0.2.
    func selectSoundSource(_ kind: SoundSourceKind) {
        guard kind == .builtInPing || kind == .localFile else { return }
        if isPlaying { stopPlayback(reason: "changing sound") }
        data.config.soundSource = kind
        data.session.savedResumePosition = 0
        lastError = nil
        audio.unload()
        Persistence.logEvent("sound-source", detail: kind.rawValue)
        save()
    }

    func selectSong(url: URL) {
        if isPlaying { stopPlayback(reason: "changing sound") }
        data.config.soundSource = .localFile
        data.config.selectedSongPath = url.path
        data.config.selectedSongLabel = url.lastPathComponent
        data.session.savedResumePosition = 0
        lastError = nil
        audio.unload()
        Persistence.logEvent("song-selected", detail: url.lastPathComponent)
        save()
    }

    /// Clears stats and timestamps; keeps sound choice, resume position,
    /// volume, account, and lifetime totals.
    func resetSession() {
        let keepPosition = data.session.savedResumePosition
        data.session = LoopaSession()
        data.session.savedResumePosition = keepPosition
        if isPlaying { playbackStartedAt = Date() }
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
    /// Also pushes lifetime stats, so it's worth calling even with zero
    /// unsynced events.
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

    /// Fire-and-forget after each trigger. Failures just leave the events
    /// queued; the next trigger or a manual Sync now retries.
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
            let source = EventSource.normalize(trigger.source)
            data.session.ticketsCompleted += 1
            data.session.completionsBySource[source, default: 0] += 1
            Persistence.appendEvent(CompletionEvent(source: source, eventName: trigger.event, occurredAt: trigger.at))
        }
        data.session.lastTriggerAt = Date()
        Persistence.logEvent("pending-applied", detail: "\(pending.count) trigger(s) arrived while Loopa was closed")
        if !isPlaying, let url = resolveSoundURL() {
            try? startPlayback(url: url, from: data.session.savedResumePosition)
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
            let message = handleTrigger(event: event, source: source)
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
            "tickets": data.session.ticketsCompleted,
            "loops": data.session.loopsCompleted,
            "playSeconds": displayedPlaySeconds,
            "volume": data.config.volume,
            "resumePosition": data.session.savedResumePosition,
            "sessionStartedAt": ISO8601DateFormatter().string(from: data.session.sessionStartedAt),
            "bySource": data.session.completionsBySource,
            "unsynced": unsyncedEventCount,
        ]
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

    /// Fold running play time into the persisted totals every ~30s so a crash
    /// or force-quit loses at most half a minute of stats.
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
