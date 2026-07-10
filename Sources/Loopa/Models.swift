import Foundation

// MARK: - Sound sources

enum SoundSourceKind: String, Codable {
    case builtInPing
    case localFile
    case localFolderPlaylist
    case appleMusicExperimental // not implemented — see README
    case spotifyFuture          // future work only
}

/// What happens when a track in a folder playlist finishes.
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

// MARK: - Playback modes

enum PlaybackMode: String, Codable, CaseIterable {
    case completion      // silent while working, play when done (classic Loopa)
    case reverse         // play while the agent works, stop when it finishes
    case permissionAlarm // quiet unless the agent is waiting on a permission prompt

    var label: String {
        switch self {
        case .completion: "Completion"
        case .reverse: "Reverse"
        case .permissionAlarm: "Permission alarm"
        }
    }

    /// Honest support notes: reverse/alarm need start/permission events, which
    /// only the Claude hook set provides today.
    var supportNote: String {
        switch self {
        case .completion:
            return "Works with every connected tool."
        case .reverse:
            return "Needs a work-start signal — Claude Code only for now (UserPromptSubmit hook). Other tools only report completions."
        case .permissionAlarm:
            return "Needs a permission signal — Claude Code only for now (Notification hook). Other tools stay silent in this mode."
        }
    }
}

// MARK: - Events

enum EventType: String, Codable {
    case completion
    case permissionWaitStart = "permission_wait_start"
    case permissionWaitEnd = "permission_wait_end"
    case workStart = "work_start"
    case workEnd = "work_end"
    case playbackStart = "playback_start"
    case playbackStop = "playback_stop"

    static func normalize(_ raw: String?) -> EventType {
        guard let raw else { return .completion }
        return EventType(rawValue: raw.lowercased()) ?? .completion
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

    // v0.2 event files have no eventType/idle fields.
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

    // Bare `loopa trigger --event Stop` (the v0.1 Claude hook command) keeps
    // counting as claude; anything else without --source is a manual poke.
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
    var soundSource: SoundSourceKind = .builtInPing
    var selectedSongPath: String?
    var selectedSongLabel: String?
    var folderPath: String?
    var folderLabel: String?
    var playlistMode: PlaylistMode = .sequential
    var newTrackPerTicket: Bool = false
    var playbackMode: PlaybackMode = .completion
    var volume: Double = 70
    var notificationsEnabled: Bool = true
    var account: AccountInfo?

    init() {}

    // Decode v0.1/v0.2 state files leniently so existing settings survive.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        selectedSongPath = try c.decodeIfPresent(String.self, forKey: .selectedSongPath)
        selectedSongLabel = try c.decodeIfPresent(String.self, forKey: .selectedSongLabel)
        folderPath = try c.decodeIfPresent(String.self, forKey: .folderPath)
        folderLabel = try c.decodeIfPresent(String.self, forKey: .folderLabel)
        playlistMode = try c.decodeIfPresent(PlaylistMode.self, forKey: .playlistMode) ?? .sequential
        newTrackPerTicket = try c.decodeIfPresent(Bool.self, forKey: .newTrackPerTicket) ?? false
        playbackMode = try c.decodeIfPresent(PlaybackMode.self, forKey: .playbackMode) ?? .completion
        volume = try c.decodeIfPresent(Double.self, forKey: .volume) ?? 70
        notificationsEnabled = try c.decodeIfPresent(Bool.self, forKey: .notificationsEnabled) ?? true
        account = try c.decodeIfPresent(AccountInfo.self, forKey: .account)
        soundSource = try c.decodeIfPresent(SoundSourceKind.self, forKey: .soundSource)
            ?? (selectedSongPath == nil ? .builtInPing : .localFile)
    }
}

// MARK: - Session stats (cleared by Reset session)

struct LoopaSession: Codable {
    var sessionStartedAt: Date = Date()
    var ticketsCompleted: Int = 0
    var loopsCompleted: Int = 0
    var totalPlaySeconds: Double = 0
    var savedResumePosition: Double = 0
    var currentTrackPath: String?
    var lastTriggerAt: Date?
    var lastStopAt: Date?
    var completionsBySource: [String: Int] = [:]
    var permissionIdleSeconds: Double = 0
    var postTicketIdleSeconds: Double = 0
    var permissionPrompts: Int = 0
    var goalTickets: Int?
    var goalReachedNotified: Bool = false

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sessionStartedAt = try c.decodeIfPresent(Date.self, forKey: .sessionStartedAt) ?? Date()
        ticketsCompleted = try c.decodeIfPresent(Int.self, forKey: .ticketsCompleted) ?? 0
        loopsCompleted = try c.decodeIfPresent(Int.self, forKey: .loopsCompleted) ?? 0
        totalPlaySeconds = try c.decodeIfPresent(Double.self, forKey: .totalPlaySeconds) ?? 0
        savedResumePosition = try c.decodeIfPresent(Double.self, forKey: .savedResumePosition) ?? 0
        currentTrackPath = try c.decodeIfPresent(String.self, forKey: .currentTrackPath)
        lastTriggerAt = try c.decodeIfPresent(Date.self, forKey: .lastTriggerAt)
        lastStopAt = try c.decodeIfPresent(Date.self, forKey: .lastStopAt)
        completionsBySource = try c.decodeIfPresent([String: Int].self, forKey: .completionsBySource) ?? [:]
        permissionIdleSeconds = try c.decodeIfPresent(Double.self, forKey: .permissionIdleSeconds) ?? 0
        postTicketIdleSeconds = try c.decodeIfPresent(Double.self, forKey: .postTicketIdleSeconds) ?? 0
        permissionPrompts = try c.decodeIfPresent(Int.self, forKey: .permissionPrompts) ?? 0
        goalTickets = try c.decodeIfPresent(Int.self, forKey: .goalTickets)
        goalReachedNotified = try c.decodeIfPresent(Bool.self, forKey: .goalReachedNotified) ?? false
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
        // v0.1 files have no lifetime block — seed it from the running session.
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

    /// mm:ss for the scrubber.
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
}
