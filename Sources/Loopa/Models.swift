import Foundation

/// User preferences that survive a session reset.
struct LoopaConfig: Codable {
    var selectedSongPath: String?
    var selectedSongLabel: String?
    var volume: Double = 70
    var notificationsEnabled: Bool = true
}

/// Stats for the current work session.
struct LoopaSession: Codable {
    var sessionStartedAt: Date = Date()
    var ticketsCompleted: Int = 0
    var loopsCompleted: Int = 0
    var totalPlaySeconds: Double = 0
    var savedResumePosition: Double = 0
    var lastTriggerAt: Date?
    var lastStopAt: Date?
}

struct LoopaData: Codable {
    var config = LoopaConfig()
    var session = LoopaSession()
}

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
