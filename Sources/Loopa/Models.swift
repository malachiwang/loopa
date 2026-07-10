import Foundation

// MARK: - Sound sources

enum SoundSourceKind: String, Codable {
    case builtInPing
    case localFile
    case appleMusicExperimental // not implemented in v0.2 — see README
    case spotifyFuture          // future work only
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
    var volume: Double = 70
    var notificationsEnabled: Bool = true
    var account: AccountInfo?

    init() {}

    // v0.1 state files have no soundSource/account keys; decode leniently so
    // existing settings survive the upgrade. A previously selected local file
    // stays selected; otherwise the built-in ping becomes the default.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        selectedSongPath = try c.decodeIfPresent(String.self, forKey: .selectedSongPath)
        selectedSongLabel = try c.decodeIfPresent(String.self, forKey: .selectedSongLabel)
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
    var lastTriggerAt: Date?
    var lastStopAt: Date?
    var completionsBySource: [String: Int] = [:]

    init() {}

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        sessionStartedAt = try c.decodeIfPresent(Date.self, forKey: .sessionStartedAt) ?? Date()
        ticketsCompleted = try c.decodeIfPresent(Int.self, forKey: .ticketsCompleted) ?? 0
        loopsCompleted = try c.decodeIfPresent(Int.self, forKey: .loopsCompleted) ?? 0
        totalPlaySeconds = try c.decodeIfPresent(Double.self, forKey: .totalPlaySeconds) ?? 0
        savedResumePosition = try c.decodeIfPresent(Double.self, forKey: .savedResumePosition) ?? 0
        lastTriggerAt = try c.decodeIfPresent(Date.self, forKey: .lastTriggerAt)
        lastStopAt = try c.decodeIfPresent(Date.self, forKey: .lastStopAt)
        completionsBySource = try c.decodeIfPresent([String: Int].self, forKey: .completionsBySource) ?? [:]
    }
}

// MARK: - Lifetime stats (never reset; what syncs to the leaderboard)

struct LoopaLifetime: Codable {
    var victoryNoiseSeconds: Double = 0
    var loopsFinished: Int = 0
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
        // v0.1 has no lifetime block — seed it from the running session so an
        // upgrade doesn't zero out someone's victory noise.
        lifetime = try c.decodeIfPresent(LoopaLifetime.self, forKey: .lifetime)
            ?? LoopaLifetime(victoryNoiseSeconds: session.totalPlaySeconds, loopsFinished: session.loopsCompleted)
    }
}

// MARK: - Completion events

struct CompletionEvent: Codable {
    var eventId: String = UUID().uuidString.lowercased()
    var source: String
    var eventName: String
    var occurredAt: Date = Date()
    var projectAlias: String?
    var syncedAt: Date?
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

    static func timeOfDay(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateStyle = .none
        f.timeStyle = .short
        return f.string(from: date)
    }
}
