import AppKit
import Combine

/// Single source of truth while the app is running. All mutations happen on
/// the main queue (IPC requests are marshalled there by SocketServer).
final class AppState: NSObject, ObservableObject {
    @Published var data: LoopaData
    @Published var isPlaying = false
    @Published var lastError: String?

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
        return data.config.selectedSongPath == nil ? "No sound selected" : "Stopped"
    }

    var songLabel: String { data.config.selectedSongLabel ?? "No sound selected" }

    /// Persisted total plus the currently running playback segment.
    var displayedPlaySeconds: Double {
        var total = data.session.totalPlaySeconds
        if let started = playbackStartedAt {
            total += Date().timeIntervalSince(started)
        }
        return total
    }

    // MARK: - Trigger (the whole point of Loopa)

    /// A completion trigger always counts a ticket. If music is already
    /// playing it just keeps going; otherwise playback resumes from the
    /// saved position.
    @discardableResult
    func handleTrigger(event: String) -> String {
        data.session.ticketsCompleted += 1
        data.session.lastTriggerAt = Date()
        let tickets = data.session.ticketsCompleted
        Persistence.logEvent("trigger", detail: "event=\(event) tickets=\(tickets)")
        defer { save() }

        if isPlaying {
            return "Ticket #\(tickets) counted. The victory music never stopped."
        }

        guard let path = data.config.selectedSongPath else {
            lastError = "No sound selected — open Loopa and pick a victory song."
            notify("Claude Code finished — but no sound is selected. Pick a victory song in Loopa.")
            return "Ticket #\(tickets) counted, but no sound is selected. Open Loopa and pick one."
        }
        guard FileManager.default.fileExists(atPath: path) else {
            lastError = "Sound file is missing: \(path)"
            notify("Claude Code finished — but the selected sound file is missing.")
            return "Ticket #\(tickets) counted, but the sound file is missing (\(path))."
        }

        do {
            let resumed = data.session.savedResumePosition > 1
            try startPlayback(from: data.session.savedResumePosition)
            notify("Claude Code finished. Loopa started.")
            return "Ticket #\(tickets) counted. Victory music \(resumed ? "resumed" : "started")."
        } catch {
            lastError = "Playback failed: \(error.localizedDescription)"
            Persistence.logEvent("error", detail: lastError)
            return "Ticket #\(tickets) counted, but playback failed: \(error.localizedDescription)"
        }
    }

    // MARK: - Playback

    private func startPlayback(from position: Double) throws {
        guard let path = data.config.selectedSongPath else { return }
        try audio.play(url: URL(fileURLWithPath: path), from: position, volume: data.config.volume)
        isPlaying = true
        lastError = nil
        playbackStartedAt = Date()
        startTicker()
    }

    func resumeFromWidget() {
        guard !isPlaying, data.config.selectedSongPath != nil else { return }
        do {
            try startPlayback(from: data.session.savedResumePosition)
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
        Persistence.logEvent("loop", detail: "loops=\(data.session.loopsCompleted)")
        save()
    }

    private func foldElapsedPlayTime() {
        if let started = playbackStartedAt {
            data.session.totalPlaySeconds += Date().timeIntervalSince(started)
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

    func selectSong(url: URL) {
        if isPlaying { stopPlayback(reason: "changing sound") }
        data.config.selectedSongPath = url.path
        data.config.selectedSongLabel = url.lastPathComponent
        data.session.savedResumePosition = 0
        lastError = nil
        audio.unload()
        Persistence.logEvent("song-selected", detail: url.lastPathComponent)
        save()
    }

    /// Clears stats and timestamps; keeps the selected song, its resume
    /// position, volume, and other preferences.
    func resetSession() {
        let keepPosition = data.session.savedResumePosition
        data.session = LoopaSession()
        data.session.savedResumePosition = keepPosition
        if isPlaying { playbackStartedAt = Date() }
        Persistence.logEvent("session-reset")
        save()
    }

    // MARK: - Pending triggers fired while the app was closed

    private func applyPendingTriggers() {
        let pending = Persistence.pendingTriggerCount()
        guard pending > 0 else { return }
        Persistence.clearPendingTriggers()
        data.session.ticketsCompleted += pending
        data.session.lastTriggerAt = Date()
        Persistence.logEvent("pending-applied", detail: "\(pending) trigger(s) arrived while Loopa was closed")
        if !isPlaying, let path = data.config.selectedSongPath, FileManager.default.fileExists(atPath: path) {
            try? startPlayback(from: data.session.savedResumePosition)
        }
        save()
    }

    // MARK: - IPC

    func handleIPC(_ request: [String: Any]) -> [String: Any] {
        switch request["command"] as? String ?? "" {
        case "ping":
            return ["ok": true, "message": "pong"]
        case "trigger":
            let event = request["event"] as? String ?? "Stop"
            let message = handleTrigger(event: event)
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
        case "status":
            return statusPayload()
        default:
            return ["ok": false, "message": "Unknown command."]
        }
    }

    func statusPayload() -> [String: Any] {
        [
            "ok": true,
            "running": true,
            "state": stateLabel,
            "sound": data.config.selectedSongLabel ?? "",
            "tickets": data.session.ticketsCompleted,
            "loops": data.session.loopsCompleted,
            "playSeconds": displayedPlaySeconds,
            "volume": data.config.volume,
            "resumePosition": data.session.savedResumePosition,
            "sessionStartedAt": ISO8601DateFormatter().string(from: data.session.sessionStartedAt),
        ]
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

    /// Fold running play time into the persisted total every ~30s so a crash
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
