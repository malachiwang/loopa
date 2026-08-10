import Foundation

/// A tiny localhost-only OTLP/HTTP (JSON) logs receiver whose sole purpose is
/// to hear Claude Code's `claude_code.tool_decision` event — the signal that
/// fires the moment the user clicks Allow / No, *before* a long approved tool
/// finishes. That's the resolution signal hooks can't provide.
///
/// It binds 127.0.0.1 only, accepts POST /v1/logs, extracts nothing but the
/// permission lifecycle metadata (decision, source, session id), and discards
/// everything else — no prompts, code, tool inputs, or file paths (Loopa never
/// enables the content-bearing OTEL_LOG_* options). It answers 200 to any
/// path so a stray metrics/traces post can't error.
final class OTelReceiver: @unchecked Sendable {
    /// Fixed loopback port Loopa registers in Claude's OTLP logs endpoint.
    /// Deliberately not the OTLP default (4317/4318) so Loopa never fights a
    /// user's own collector.
    static let port: UInt16 = 4319
    static var logsEndpoint: String { "http://127.0.0.1:\(port)/v1/logs" }

    struct Decision {
        let sessionID: String?
        let decision: String   // "accept" | "reject"
        let source: String?    // user_temporary | user_permanent | user_reject | user_abort | config | ...
    }

    private var listenFD: Int32 = -1
    private let queue = DispatchQueue(label: "loopa.otel.receiver")
    private var onDecision: ((Decision) -> Void)?

    /// Starts listening. Returns false if the port can't be bound (e.g. taken);
    /// the caller then relies on the hook fallback and says so in diagnostics.
    @discardableResult
    func start(onDecision: @escaping (Decision) -> Void) -> Bool {
        self.onDecision = onDecision
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        guard fd >= 0 else {
            Persistence.logEvent("otel", detail: "socket() failed errno=\(errno)")
            return false
        }
        var yes: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &yes, socklen_t(MemoryLayout<Int32>.size))
        var addr = sockaddr_in()
        addr.sin_family = sa_family_t(AF_INET)
        addr.sin_port = Self.port.bigEndian
        addr.sin_addr.s_addr = inet_addr("127.0.0.1") // loopback only
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0 else {
            Persistence.logEvent("otel", detail: "bind(127.0.0.1:\(Self.port)) failed errno=\(errno)")
            close(fd)
            return false
        }
        guard listen(fd, 16) == 0 else {
            Persistence.logEvent("otel", detail: "listen failed errno=\(errno)")
            close(fd)
            return false
        }
        listenFD = fd
        queue.async { [weak self] in self?.acceptLoop() }
        Persistence.logEvent("otel", detail: "listening on 127.0.0.1:\(Self.port)")
        return true
    }

    func stop() {
        let fd = listenFD
        listenFD = -1
        if fd >= 0 { close(fd) }
    }

    private func acceptLoop() {
        while listenFD >= 0 {
            let client = accept(listenFD, nil, nil)
            if client < 0 {
                if errno == EINTR { continue }
                break
            }
            handle(client: client)
        }
    }

    private func handle(client: Int32) {
        defer { close(client) }
        var data = Data()
        var buf = [UInt8](repeating: 0, count: 16_384)
        // Read the full HTTP request: headers, then Content-Length bytes.
        var headerEnd: Range<Data.Index>?
        while data.count < 4_000_000 {
            let n = recv(client, &buf, buf.count, 0)
            if n <= 0 { break }
            data.append(contentsOf: buf[0..<n])
            if headerEnd == nil { headerEnd = data.range(of: Data("\r\n\r\n".utf8)) }
            if let he = headerEnd {
                let headerText = String(data: data.prefix(upTo: he.lowerBound), encoding: .utf8) ?? ""
                let contentLength = Self.contentLength(headerText)
                let bodyStart = he.upperBound
                if data.count - bodyStart >= contentLength { break }
            }
        }
        // Always answer 200 so the exporter is happy and closes cleanly.
        let response = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: 2\r\nConnection: close\r\n\r\n{}"
        _ = Array(response.utf8).withUnsafeBytes { send(client, $0.baseAddress, $0.count, 0) }

        guard let he = headerEnd else { return }
        let headerText = String(data: data.prefix(upTo: he.lowerBound), encoding: .utf8) ?? ""
        guard headerText.hasPrefix("POST"), headerText.lowercased().contains("/v1/logs") else { return }
        let body = data.suffix(from: he.upperBound)
        let decisions = Self.parseDecisions(body)
        for decision in decisions {
            onDecision?(decision)
        }
        // Diagnostic (metadata only): a payload that names tool_decision but
        // parses to nothing means the OTLP shape drifted — catch it without
        // ever logging body content. Normal metrics/other-log posts stay
        // silent because they don't contain the marker.
        if decisions.isEmpty, body.range(of: Data("tool_decision".utf8)) != nil {
            Persistence.logEvent("otel-parse-miss", detail: "bytes=\(body.count)")
        }
    }

    private static func contentLength(_ headers: String) -> Int {
        for line in headers.components(separatedBy: "\r\n") {
            let parts = line.split(separator: ":", maxSplits: 1)
            if parts.count == 2, parts[0].lowercased().trimmingCharacters(in: .whitespaces) == "content-length" {
                return Int(parts[1].trimmingCharacters(in: .whitespaces)) ?? 0
            }
        }
        return 0
    }

    /// Pulls tool_decision events out of an OTLP/HTTP JSON logs payload,
    /// reading only decision/source/session.id. Compression is disabled in the
    /// config Loopa writes, so the body is plain JSON.
    static func parseDecisions(_ body: Data) -> [Decision] {
        guard let root = try? JSONSerialization.jsonObject(with: body) as? [String: Any] else { return [] }
        var out: [Decision] = []
        for rl in root["resourceLogs"] as? [[String: Any]] ?? [] {
            for sl in rl["scopeLogs"] as? [[String: Any]] ?? [] {
                for rec in sl["logRecords"] as? [[String: Any]] ?? [] {
                    let attrs = attributes(rec["attributes"] as? [[String: Any]] ?? [])
                    let name = attrs["event.name"] ?? bodyString(rec["body"])
                    guard name == "tool_decision" || name.contains("tool_decision"),
                          let decision = attrs["decision"] else { continue }
                    out.append(Decision(
                        sessionID: attrs["session.id"] ?? attrs["session_id"],
                        decision: decision,
                        source: attrs["source"]
                    ))
                }
            }
        }
        return out
    }

    private static func attributes(_ list: [[String: Any]]) -> [String: String] {
        var map: [String: String] = [:]
        for a in list {
            guard let key = a["key"] as? String, let v = a["value"] as? [String: Any] else { continue }
            if let s = v["stringValue"] as? String { map[key] = s }
            else if let i = v["intValue"] { map[key] = "\(i)" }
            else if let b = v["boolValue"] as? Bool { map[key] = "\(b)" }
        }
        return map
    }

    private static func bodyString(_ body: Any?) -> String {
        (body as? [String: Any])?["stringValue"] as? String ?? ""
    }
}
