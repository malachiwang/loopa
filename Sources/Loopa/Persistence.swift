import Foundation

/// All state lives under ~/Library/Application Support/Loopa/ — nothing leaves the machine.
enum Persistence {
    static let directory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("Loopa", isDirectory: true)
    }()

    static var stateURL: URL { directory.appendingPathComponent("state.json") }
    static var socketURL: URL { directory.appendingPathComponent("loopa.sock") }
    static var eventsURL: URL { directory.appendingPathComponent("events.log") }
    static var pendingURL: URL { directory.appendingPathComponent("pending.json") }

    static func ensureDirectory() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    private static var encoder: JSONEncoder {
        let e = JSONEncoder()
        e.dateEncodingStrategy = .iso8601
        e.outputFormatting = [.prettyPrinted, .sortedKeys]
        return e
    }

    private static var decoder: JSONDecoder {
        let d = JSONDecoder()
        d.dateDecodingStrategy = .iso8601
        return d
    }

    static func loadData() -> LoopaData {
        guard let raw = try? Data(contentsOf: stateURL),
              let data = try? decoder.decode(LoopaData.self, from: raw) else {
            return LoopaData()
        }
        return data
    }

    static func save(_ data: LoopaData) {
        ensureDirectory()
        guard let raw = try? encoder.encode(data) else { return }
        try? raw.write(to: stateURL, options: .atomic)
    }

    // MARK: - Events log (capped)

    static func logEvent(_ event: String, detail: String? = nil) {
        ensureDirectory()
        let stamp = ISO8601DateFormatter().string(from: Date())
        var line = "\(stamp) \(event)"
        if let detail, !detail.isEmpty { line += " — \(detail)" }
        line += "\n"
        guard let bytes = line.data(using: .utf8) else { return }
        if let handle = try? FileHandle(forWritingTo: eventsURL) {
            handle.seekToEndOfFile()
            handle.write(bytes)
            try? handle.close()
        } else {
            try? bytes.write(to: eventsURL)
        }
        trimEventsIfNeeded()
    }

    private static func trimEventsIfNeeded(maxLines: Int = 200) {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: eventsURL.path),
              let size = attrs[.size] as? Int, size > 64_000,
              let contents = try? String(contentsOf: eventsURL, encoding: .utf8) else { return }
        let kept = contents
            .split(separator: "\n", omittingEmptySubsequences: true)
            .suffix(maxLines)
            .joined(separator: "\n") + "\n"
        try? kept.data(using: .utf8)?.write(to: eventsURL, options: .atomic)
    }

    // MARK: - Pending triggers (recorded when the app isn't running)

    static func pendingTriggerCount() -> Int {
        guard let raw = try? Data(contentsOf: pendingURL),
              let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any] else { return 0 }
        return obj["pendingTriggers"] as? Int ?? 0
    }

    static func recordPendingTrigger() {
        ensureDirectory()
        let obj: [String: Any] = [
            "pendingTriggers": pendingTriggerCount() + 1,
            "lastTriggerAt": ISO8601DateFormatter().string(from: Date()),
        ]
        guard let raw = try? JSONSerialization.data(withJSONObject: obj, options: [.prettyPrinted]) else { return }
        try? raw.write(to: pendingURL, options: .atomic)
    }

    static func clearPendingTriggers() {
        try? FileManager.default.removeItem(at: pendingURL)
    }
}
