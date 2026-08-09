import Foundation

/// All state lives under ~/Library/Application Support/Loopa/ — nothing leaves
/// the machine unless the user signs in and syncs.
enum Persistence {
    static let directory: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        return base.appendingPathComponent("Loopa", isDirectory: true)
    }()

    static var stateURL: URL { directory.appendingPathComponent("state.json") }
    static var socketURL: URL { directory.appendingPathComponent("loopa.sock") }
    static var lockURL: URL { directory.appendingPathComponent("loopa.lock") }
    static var eventsLogURL: URL { directory.appendingPathComponent("events.log") }
    static var eventsStoreURL: URL { directory.appendingPathComponent("events.json") }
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

    // MARK: - Completion event store (structured, capped, sync queue)

    static let maxStoredEvents = 500

    static func loadEvents() -> [CompletionEvent] {
        guard let raw = try? Data(contentsOf: eventsStoreURL),
              let events = try? decoder.decode([CompletionEvent].self, from: raw) else {
            return []
        }
        return events
    }

    static func saveEvents(_ events: [CompletionEvent]) {
        ensureDirectory()
        let capped = Array(events.suffix(maxStoredEvents))
        guard let raw = try? encoder.encode(capped) else { return }
        try? raw.write(to: eventsStoreURL, options: .atomic)
    }

    static func appendEvent(_ event: CompletionEvent) {
        var events = loadEvents()
        events.append(event)
        saveEvents(events)
    }

    // MARK: - Human-readable log (capped)

    static func logEvent(_ event: String, detail: String? = nil) {
        ensureDirectory()
        let stamp = ISO8601DateFormatter().string(from: Date())
        var line = "\(stamp) \(event)"
        if let detail, !detail.isEmpty { line += " — \(detail)" }
        line += "\n"
        guard let bytes = line.data(using: .utf8) else { return }
        if let handle = try? FileHandle(forWritingTo: eventsLogURL) {
            handle.seekToEndOfFile()
            handle.write(bytes)
            try? handle.close()
        } else {
            try? bytes.write(to: eventsLogURL)
        }
        trimLogIfNeeded()
    }

    private static func trimLogIfNeeded(maxLines: Int = 200) {
        guard let attrs = try? FileManager.default.attributesOfItem(atPath: eventsLogURL.path),
              let size = attrs[.size] as? Int, size > 64_000,
              let contents = try? String(contentsOf: eventsLogURL, encoding: .utf8) else { return }
        let kept = contents
            .split(separator: "\n", omittingEmptySubsequences: true)
            .suffix(maxLines)
            .joined(separator: "\n") + "\n"
        try? kept.data(using: .utf8)?.write(to: eventsLogURL, options: .atomic)
    }

    // MARK: - Pending triggers (recorded when the app isn't running)

    struct PendingTrigger: Codable {
        var event: String
        var source: String
        var at: Date
        var type: String? // event type; nil (older entries) means completion
    }

    static func loadPendingTriggers() -> [PendingTrigger] {
        guard let raw = try? Data(contentsOf: pendingURL) else { return [] }
        if let list = try? decoder.decode([PendingTrigger].self, from: raw) {
            return list
        }
        // v0.1 format: {"pendingTriggers": n}. Those came from the v0.1 Claude
        // Stop hook, so count them as claude/Stop.
        if let obj = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
           let count = obj["pendingTriggers"] as? Int, count > 0 {
            return (0..<count).map { _ in PendingTrigger(event: "Stop", source: "claude", at: Date()) }
        }
        return []
    }

    static func recordPendingTrigger(event: String, source: String, type: String = "completion") {
        ensureDirectory()
        var pending = loadPendingTriggers()
        pending.append(PendingTrigger(event: event, source: source, at: Date(), type: type))
        guard let raw = try? encoder.encode(pending.suffix(200).map { $0 }) else { return }
        try? raw.write(to: pendingURL, options: .atomic)
    }

    static func clearPendingTriggers() {
        try? FileManager.default.removeItem(at: pendingURL)
    }
}
