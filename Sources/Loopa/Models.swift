import Foundation

// MARK: - Agent sound states (the user-facing model)
//
// Users configure sounds by what the agent is doing, not by abstract mode
// names. Internally these map onto the canonical event stream:
//   Done    ← completion            (agent_work_finished)
//   Paused  ← permission_wait_start (agent_permission_started)
//   Working ← work_start            (agent_work_started)

enum AgentSoundState: String, Codable, CaseIterable {
    case done, paused, working

    var label: String {
        switch self {
        case .done: "Done"
        case .paused: "Paused"
        case .working: "Working"
        }
    }

    /// Honest support notes — only Claude emits paused/working signals today.
    var supportNote: String {
        switch self {
        case .done: "Detected for Claude Code and Codex (Gemini/Grok via wrappers)."
        case .paused: "Claude Code only for now (Notification hook)."
        case .working: "Claude Code only for now (UserPromptSubmit hook)."
        }
    }
}

// MARK: - Sound sources

enum SoundSourceKind: String, Codable {
    case builtInPing
    case builtInAlarm
    case localFile
    case localFolderPlaylist
    case spotify                // real: desktop-app control via AppleScript
    case appleMusicExperimental // blocked on MusicKit entitlement — see README
    case spotifyFuture          // legacy decode compat (pre-v0.7)
}

enum PlaylistMode: String, Codable {
    case repeatOne   // loop the current track
    case sequential  // next track in name order, wrap around
    case shuffle     // random different track

    var label: String {
        switch self {
        case .repeatOne: "Repeat one"
        case .sequential: "In order"
        case .shuffle: "Shuffle"
        }
    }
}

/// One state's sound configuration: what plays for Done, Paused, or Working.
struct SoundSetting: Codable {
    var enabled: Bool = true
    var kind: SoundSourceKind = .builtInPing
    var filePath: String?
    var fileLabel: String?
    var folderPath: String?
    var folderLabel: String?
    var playlistMode: PlaylistMode = .sequential
    var newTrackPerEvent: Bool = false
    /// A provider catalog selection (Spotify/Apple Music, later). Stored
    /// provider-neutrally; unused until a provider reports `.ready`.
    var providerItem: ProviderItem?

    init(enabled: Bool = true, kind: SoundSourceKind = .builtInPing) {
        self.enabled = enabled
        self.kind = kind
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        enabled = try c.decodeIfPresent(Bool.self, forKey: .enabled) ?? true
        kind = try c.decodeIfPresent(SoundSourceKind.self, forKey: .kind) ?? .builtInPing
        filePath = try c.decodeIfPresent(String.self, forKey: .filePath)
        fileLabel = try c.decodeIfPresent(String.self, forKey: .fileLabel)
        folderPath = try c.decodeIfPresent(String.self, forKey: .folderPath)
        folderLabel = try c.decodeIfPresent(String.self, forKey: .folderLabel)
        playlistMode = try c.decodeIfPresent(PlaylistMode.self, forKey: .playlistMode) ?? .sequential
        newTrackPerEvent = try c.decodeIfPresent(Bool.self, forKey: .newTrackPerEvent) ?? false
        providerItem = try c.decodeIfPresent(ProviderItem.self, forKey: .providerItem)
    }
}

// MARK: - Events

enum EventType: String, Codable {
    case completion
    case permissionWaitStart = "permission_wait_start"
    case permissionWaitEnd = "permission_wait_end"
    case workStart = "work_start"
    case workEnd = "work_end"
    /// Claude resumed executing tools (PostToolUse) or denied one
    /// (PermissionDenied) — the earliest supported signal that a permission
    /// wait has ended. Used only to end an active wait; never counts or plays.
    case workResume = "work_resume"
    case playbackStart = "playback_start"
    case playbackStop = "playback_stop"

    /// Absent means completion (v0.1 hooks sent no type). A present-but-
    /// unknown type returns nil: malformed events must fail safely instead of
    /// being counted as finished tickets.
    static func parse(_ raw: String?) -> EventType? {
        guard let raw, !raw.isEmpty else { return .completion }
        return EventType(rawValue: raw.lowercased())
    }
}

enum IdleCategory: String, Codable {
    case permissionIdle = "permission_idle"
    case postTicketIdle = "post_ticket_idle"
}

struct CompletionEvent: Codable {
    var eventId: String = UUID().uuidString.lowercased()
    var source: String
    var eventName: String
    var eventType: EventType = .completion
    var occurredAt: Date = Date()
    var modelName: String?      // only populated when a tool reports it safely; never guessed
    var projectAlias: String?
    var idleCategory: IdleCategory?
    var idleSeconds: Double?
    var durationSeconds: Double?
    var syncedAt: Date?

    init(source: String, eventName: String, eventType: EventType = .completion,
         occurredAt: Date = Date(), idleCategory: IdleCategory? = nil,
         idleSeconds: Double? = nil, durationSeconds: Double? = nil) {
        self.source = source
        self.eventName = eventName
        self.eventType = eventType
        self.occurredAt = occurredAt
        self.idleCategory = idleCategory
        self.idleSeconds = idleSeconds
        self.durationSeconds = durationSeconds
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        eventId = try c.decodeIfPresent(String.self, forKey: .eventId) ?? UUID().uuidString.lowercased()
        source = try c.decodeIfPresent(String.self, forKey: .source) ?? "unknown"
        eventName = try c.decodeIfPresent(String.self, forKey: .eventName) ?? "unknown"
        eventType = try c.decodeIfPresent(EventType.self, forKey: .eventType) ?? .completion
        occurredAt = try c.decodeIfPresent(Date.self, forKey: .occurredAt) ?? Date()
        modelName = try c.decodeIfPresent(String.self, forKey: .modelName)
        projectAlias = try c.decodeIfPresent(String.self, forKey: .projectAlias)
        idleCategory = try c.decodeIfPresent(IdleCategory.self, forKey: .idleCategory)
        idleSeconds = try c.decodeIfPresent(Double.self, forKey: .idleSeconds)
        durationSeconds = try c.decodeIfPresent(Double.self, forKey: .durationSeconds)
        syncedAt = try c.decodeIfPresent(Date.self, forKey: .syncedAt)
    }
}

enum EventSource {
    static let known: Set<String> = ["claude", "codex", "gemini", "grok", "manual", "unknown"]

    static func normalize(_ raw: String?) -> String {
        guard let raw, !raw.isEmpty else { return "unknown" }
        let s = raw.lowercased()
        return known.contains(s) ? s : "unknown"
    }

    static func defaultSource(forEvent event: String) -> String {
        event == "Stop" ? "claude" : "manual"
    }
}

// MARK: - Account

struct AccountInfo: Codable {
    var serverURL: String
    var token: String
    var username: String
}

// MARK: - Config (survives session resets)

struct LoopaConfig: Codable {
    var doneSound = SoundSetting(enabled: true, kind: .builtInPing)
    var pausedSound = SoundSetting(enabled: true, kind: .builtInAlarm)
    var workingSound = SoundSetting(enabled: false, kind: .builtInPing)
    var volume: Double = 70
    var notificationsEnabled: Bool = true
    var onboardingCompleted: Bool = false
    var account: AccountInfo?

    init() {}

    func sound(for state: AgentSoundState) -> SoundSetting {
        switch state {
        case .done: doneSound
        case .paused: pausedSound
        case .working: workingSound
        }
    }

    mutating func setSound(_ setting: SoundSetting, for state: AgentSoundState) {
        switch state {
        case .done: doneSound = setting
        case .paused: pausedSound = setting
        case .working: workingSound = setting
        }
    }

    enum CodingKeys: String, CodingKey {
        case doneSound, pausedSound, workingSound
        case volume, notificationsEnabled, onboardingCompleted, account
        // v0.4 legacy keys, read for migration only.
        case soundSource, selectedSongPath, selectedSongLabel
        case folderPath, folderLabel, playlistMode, newTrackPerTicket, playbackMode
    }

    // Legacy keys are decode-only; encoding writes the v0.5 schema.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(doneSound, forKey: .doneSound)
        try c.encode(pausedSound, forKey: .pausedSound)
        try c.encode(workingSound, forKey: .workingSound)
        try c.encode(volume, forKey: .volume)
        try c.encode(notificationsEnabled, forKey: .notificationsEnabled)
        try c.encode(onboardingCompleted, forKey: .onboardingCompleted)
        try c.encodeIfPresent(account, forKey: .account)
    }

    // Migrates v0.4 state (single sound + playback mode) into the per-state
    // soundboard, preserving the old behavior exactly:
    //   completion mode      → old sound plays on Done
    //   permissionAlarm mode → old sound plays on Paused
    //   reverse mode         → old sound plays on Working
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        volume = try c.decodeIfPresent(Double.self, forKey: .volume) ?? 70
        notificationsEnabled = try c.decodeIfPresent(Bool.self, forKey: .notificationsEnabled) ?? true
        account = try c.decodeIfPresent(AccountInfo.self, forKey: .account)

        if let done = try c.decodeIfPresent(SoundSetting.self, forKey: .doneSound) {
            // v0.5+ file: read the soundboard directly.
            doneSound = done
            pausedSound = try c.decodeIfPresent(SoundSetting.self, forKey: .pausedSound) ?? SoundSetting(enabled: true, kind: .builtInAlarm)
            workingSound = try c.decodeIfPresent(SoundSetting.self, forKey: .workingSound) ?? SoundSetting(enabled: false)
            onboardingCompleted = try c.decodeIfPresent(Bool.self, forKey: .onboardingCompleted) ?? false
            return
        }

        // v0.4 or older file.
        onboardingCompleted = true // existing users don't need onboarding
        var legacy = SoundSetting(enabled: true, kind: .builtInPing)
        if let kindRaw = try c.decodeIfPresent(String.self, forKey: .soundSource) {
            switch kindRaw {
            case "localFile": legacy.kind = .localFile
            case "localFolderPlaylist": legacy.kind = .localFolderPlaylist
            default: legacy.kind = .builtInPing
            }
        } else if (try c.decodeIfPresent(String.self, forKey: .selectedSongPath)) != nil {
            legacy.kind = .localFile
        }
        legacy.filePath = try c.decodeIfPresent(String.self, forKey: .selectedSongPath)
        legacy.fileLabel = try c.decodeIfPresent(String.self, forKey: .selectedSongLabel)
        legacy.folderPath = try c.decodeIfPresent(String.self, forKey: .folderPath)
        legacy.folderLabel = try c.decodeIfPresent(String.self, forKey: .folderLabel)
        legacy.playlistMode = try c.decodeIfPresent(PlaylistMode.self, forKey: .playlistMode) ?? .sequential
        legacy.newTrackPerEvent = try c.decodeIfPresent(Bool.self, forKey: .newTrackPerTicket) ?? false

        let mode = try c.decodeIfPresent(String.self, forKey: .playbackMode) ?? "completion"
        switch mode {
        case "reverse":
            workingSound = legacy
            doneSound = SoundSetting(enabled: false)
            pausedSound = SoundSetting(enabled: false, kind: .builtInAlarm)
        case "permissionAlarm":
            pausedSound = legacy
            doneSound = SoundSetting(enabled: false)
            workingSound = SoundSetting(enabled: false)
        default:
            doneSound = legacy
            pausedSound = SoundSetting(enabled: false, kind: .builtInAlarm)
            workingSound = SoundSetting(enabled: false)
        }
    }
}

// MARK: - Session stats (cleared by Reset session)

/// Where a state's sound left off, so Done retriggers resume mid-song.
struct PlaybackMemory: Codable {
    var trackPath: String?
    var resumePosition: Double = 0
}

struct LoopaSession: Codable {
    var sessionStartedAt: Date = Date()
    var ticketsCompleted: Int = 0
    var loopsCompleted: Int = 0
    var totalPlaySeconds: Double = 0
    var playbackMemory: [String: PlaybackMemory] = [:] // keyed by AgentSoundState.rawValue
    var lastTriggerAt: Date?
    var lastStopAt: Date?
    var completionsBySource: [String: Int] = [:]
    var permissionIdleSeconds: Double = 0
    var postTicketIdleSeconds: Double = 0
    var permissionPrompts: Int = 0
    var goalTickets: Int?
    var goalReachedNotified: Bool = false

    init() {}

    enum CodingKeys: String, CodingKey {
        case sessionStartedAt, ticketsCompleted, loopsCompleted, totalPlaySeconds
        case playbackMemory, lastTriggerAt, lastStopAt, completionsBySource
        case permissionIdleSeconds, postTicketIdleSeconds, permissionPrompts
        case goalTickets, goalReachedNotified
        // v0.4 legacy keys, read for migration only.
        case savedResumePosition, currentTrackPath
    }

    // Legacy keys are decode-only; encoding writes the v0.5 schema.
    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(sessionStartedAt, forKey: .sessionStartedAt)
        try c.encode(ticketsCompleted, forKey: .ticketsCompleted)
        try c.encode(loopsCompleted, forKey: .loopsCompleted)
        try c.encode(totalPlaySeconds, forKey: .totalPlaySeconds)
        try c.encode(playbackMemory, forKey: .playbackMemory)
        try c.encodeIfPresent(lastTriggerAt, forKey: .lastTriggerAt)
        try c.encodeIfPresent(lastStopAt, forKey: .lastStopAt)
        try c.encode(completionsBySource, forKey: .completionsBySource)
        try c.encode(permissionIdleSeconds, forKey: .permissionIdleSeconds)
        try c.encode(postTicketIdleSeconds, forKey: .postTicketIdleSeconds)
        try c.encode(permissionPrompts, forKey: .permissionPrompts)
        try c.encodeIfPresent(goalTickets, forKey: .goalTickets)
        try c.encode(goalReachedNotified, forKey: .goalReachedNotified)
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sessionStartedAt = try c.decodeIfPresent(Date.self, forKey: .sessionStartedAt) ?? Date()
        ticketsCompleted = try c.decodeIfPresent(Int.self, forKey: .ticketsCompleted) ?? 0
        loopsCompleted = try c.decodeIfPresent(Int.self, forKey: .loopsCompleted) ?? 0
        totalPlaySeconds = try c.decodeIfPresent(Double.self, forKey: .totalPlaySeconds) ?? 0
        playbackMemory = try c.decodeIfPresent([String: PlaybackMemory].self, forKey: .playbackMemory) ?? [:]
        lastTriggerAt = try c.decodeIfPresent(Date.self, forKey: .lastTriggerAt)
        lastStopAt = try c.decodeIfPresent(Date.self, forKey: .lastStopAt)
        completionsBySource = try c.decodeIfPresent([String: Int].self, forKey: .completionsBySource) ?? [:]
        permissionIdleSeconds = try c.decodeIfPresent(Double.self, forKey: .permissionIdleSeconds) ?? 0
        postTicketIdleSeconds = try c.decodeIfPresent(Double.self, forKey: .postTicketIdleSeconds) ?? 0
        permissionPrompts = try c.decodeIfPresent(Int.self, forKey: .permissionPrompts) ?? 0
        goalTickets = try c.decodeIfPresent(Int.self, forKey: .goalTickets)
        goalReachedNotified = try c.decodeIfPresent(Bool.self, forKey: .goalReachedNotified) ?? false
        // v0.4 kept one resume position; it belonged to the main (Done) music.
        if playbackMemory.isEmpty,
           let legacyPosition = try c.decodeIfPresent(Double.self, forKey: .savedResumePosition) {
            let legacyTrack = try c.decodeIfPresent(String.self, forKey: .currentTrackPath)
            playbackMemory[AgentSoundState.done.rawValue] = PlaybackMemory(trackPath: legacyTrack, resumePosition: legacyPosition)
        }
    }

    func memory(for state: AgentSoundState) -> PlaybackMemory {
        playbackMemory[state.rawValue] ?? PlaybackMemory()
    }

    mutating func setMemory(_ memory: PlaybackMemory, for state: AgentSoundState) {
        playbackMemory[state.rawValue] = memory
    }
}

// MARK: - Lifetime stats (never reset; what syncs to the leaderboard)

struct LoopaLifetime: Codable {
    var victoryNoiseSeconds: Double = 0
    var loopsFinished: Int = 0
    var permissionIdleSeconds: Double = 0
    var postTicketIdleSeconds: Double = 0
    var permissionPrompts: Int = 0

    init(victoryNoiseSeconds: Double = 0, loopsFinished: Int = 0) {
        self.victoryNoiseSeconds = victoryNoiseSeconds
        self.loopsFinished = loopsFinished
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        victoryNoiseSeconds = try c.decodeIfPresent(Double.self, forKey: .victoryNoiseSeconds) ?? 0
        loopsFinished = try c.decodeIfPresent(Int.self, forKey: .loopsFinished) ?? 0
        permissionIdleSeconds = try c.decodeIfPresent(Double.self, forKey: .permissionIdleSeconds) ?? 0
        postTicketIdleSeconds = try c.decodeIfPresent(Double.self, forKey: .postTicketIdleSeconds) ?? 0
        permissionPrompts = try c.decodeIfPresent(Int.self, forKey: .permissionPrompts) ?? 0
    }
}

// MARK: - Root state

struct LoopaData: Codable {
    var config = LoopaConfig()
    var session = LoopaSession()
    var lifetime = LoopaLifetime()

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        config = try c.decodeIfPresent(LoopaConfig.self, forKey: .config) ?? LoopaConfig()
        session = try c.decodeIfPresent(LoopaSession.self, forKey: .session) ?? LoopaSession()
        lifetime = try c.decodeIfPresent(LoopaLifetime.self, forKey: .lifetime)
            ?? LoopaLifetime(victoryNoiseSeconds: session.totalPlaySeconds, loopsFinished: session.loopsCompleted)
    }
}

// MARK: - Shared helpers

struct LoopaError: LocalizedError {
    let message: String
    init(_ message: String) { self.message = message }
    var errorDescription: String? { message }
}

enum Format {
    static func duration(_ seconds: Double) -> String {
        let s = Int(seconds.rounded())
        let h = s / 3600
        let m = (s % 3600) / 60
        let sec = s % 60
        if h > 0 { return String(format: "%dh %02dm %02ds", h, m, sec) }
        if m > 0 { return String(format: "%dm %02ds", m, sec) }
        return "\(sec)s"
    }

    static func clock(_ seconds: Double) -> String {
        let s = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", s / 60, s % 60)
    }

    static func timeOfDay(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .none
        f.timeStyle = .short
        return f.string(from: date)
    }

    /// "just now", "3m ago", "2h ago", "5d ago" — for last-heard hook checks.
    static func relative(_ date: Date) -> String {
        let seconds = Date().timeIntervalSince(date)
        if seconds < 60 { return "just now" }
        if seconds < 3600 { return "\(Int(seconds / 60))m ago" }
        if seconds < 86_400 { return "\(Int(seconds / 3600))h ago" }
        return "\(Int(seconds / 86_400))d ago"
    }
}
