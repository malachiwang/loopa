import Foundation

/// Talks to the Loopa website. The payload is deliberately tiny: event IDs,
/// sources, event names, timestamps, and two lifetime counters. Never code,
/// prompts, repo contents, file paths, or the selected song.
struct SyncOutcome {
    let accepted: Int
    let duplicates: Int
}

enum SyncClient {
    /// GET /api/me — validates a token and returns the username.
    /// Blocking; never call on the main thread.
    static func validate(serverURL: String, token: String) throws -> String {
        var req = URLRequest(url: try endpoint(serverURL, "/api/me"))
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let (data, status) = try perform(req)
        guard status == 200 else {
            throw LoopaError("Server said \(status) — check the server URL and token.")
        }
        guard let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let username = obj["username"] as? String else {
            throw LoopaError("Unexpected response from server — is that a Loopa server?")
        }
        return username
    }

    /// POST /api/sync — idempotent on event_id; lifetime stats are max-merged
    /// server-side so re-sending never double-counts.
    /// Blocking; never call on the main thread.
    static func sync(account: AccountInfo, events: [CompletionEvent], lifetime: LoopaLifetime) throws -> SyncOutcome {
        var req = URLRequest(url: try endpoint(account.serverURL, "/api/sync"))
        req.httpMethod = "POST"
        req.setValue("Bearer \(account.token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")

        let iso = ISO8601DateFormatter()
        // The complete field list. Nothing else ever goes in: no code, prompts,
        // outputs, file paths, repo names, or shell history.
        let eventPayloads: [[String: Any]] = events.map { e in
            var payload: [String: Any] = [
                "event_id": e.eventId,
                "source": e.source,
                "event_name": e.eventName,
                "event_type": e.eventType.rawValue,
                "occurred_at": iso.string(from: e.occurredAt),
            ]
            if let alias = e.projectAlias { payload["project_alias"] = alias }
            if let model = e.modelName { payload["model_name"] = model }
            if let category = e.idleCategory { payload["idle_category"] = category.rawValue }
            if let idle = e.idleSeconds { payload["idle_seconds"] = Int(idle.rounded()) }
            if let duration = e.durationSeconds { payload["duration_seconds"] = Int(duration.rounded()) }
            return payload
        }
        let body: [String: Any] = [
            "events": eventPayloads,
            "stats": [
                "victory_noise_seconds": Int(lifetime.victoryNoiseSeconds.rounded()),
                "loops_finished": lifetime.loopsFinished,
                "permission_idle_seconds": Int(lifetime.permissionIdleSeconds.rounded()),
                "post_ticket_idle_seconds": Int(lifetime.postTicketIdleSeconds.rounded()),
                "permission_prompts": lifetime.permissionPrompts,
            ],
        ]
        req.httpBody = try JSONSerialization.data(withJSONObject: body)

        let (data, status) = try perform(req)
        guard status == 200 else {
            let detail = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["error"] as? String
            throw LoopaError("Sync failed: server said \(status)\(detail.map { " (\($0))" } ?? "").")
        }
        let obj = (try? JSONSerialization.jsonObject(with: data) as? [String: Any]) ?? [:]
        return SyncOutcome(
            accepted: obj["accepted"] as? Int ?? 0,
            duplicates: obj["duplicates"] as? Int ?? 0
        )
    }

    // MARK: - Internals

    private static func endpoint(_ serverURL: String, _ path: String) throws -> URL {
        let trimmed = serverURL.hasSuffix("/") ? String(serverURL.dropLast()) : serverURL
        guard let url = URL(string: trimmed + path),
              let scheme = url.scheme, ["http", "https"].contains(scheme) else {
            throw LoopaError("Invalid server URL: \(serverURL)")
        }
        return url
    }

    private static func perform(_ req: URLRequest) throws -> (Data, Int) {
        var request = req
        request.timeoutInterval = 8
        var result: (Data, Int)?
        var failure: Error?
        let sem = DispatchSemaphore(value: 0)
        URLSession.shared.dataTask(with: request) { data, resp, err in
            if let err {
                failure = err
            } else if let http = resp as? HTTPURLResponse {
                result = (data ?? Data(), http.statusCode)
            }
            sem.signal()
        }.resume()
        _ = sem.wait(timeout: .now() + 10)
        if let failure {
            throw LoopaError("Network error: \(failure.localizedDescription)")
        }
        guard let result else {
            throw LoopaError("No response from the server — is it running?")
        }
        return result
    }
}
