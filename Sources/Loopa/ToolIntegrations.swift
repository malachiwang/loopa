import Foundation

// MARK: - Tools

enum Tool: String, CaseIterable {
    case claude, codex, gemini, grok

    /// The compact widget shows only the core three; Grok stays available
    /// via the CLI (copy-hook/test-hook) without cluttering the widget.
    static let widgetTools: [Tool] = [.claude, .codex, .gemini]

    var displayName: String {
        switch self {
        case .claude: "Claude Code"
        case .codex: "Codex"
        case .gemini: "Gemini CLI"
        case .grok: "Grok"
        }
    }

    var source: String { rawValue }

    var eventName: String {
        switch self {
        case .claude: "Stop"
        case .codex: "AgentTurnComplete"
        case .gemini: "GeminiHook"
        case .grok: "GrokHook"
        }
    }

    var canAutoInstall: Bool { self == .claude || self == .codex }

    var blurb: String {
        switch self {
        case .claude: "Five hooks: Stop, Notification, UserPromptSubmit, plus PostToolUse & PermissionDenied so the Paused alarm stops when a permission is resolved. Powers all playback modes and idle stats."
        case .codex: "notify setting — fires when an agent turn completes."
        case .gemini: "No hook API, so a shell wrapper fires when a run ends."
        case .grok: "Same wrapper trick as Gemini. Lightly tested at best."
        }
    }

    var snippet: String {
        switch self {
        case .claude: ClaudeIntegration.snippet
        case .codex: CodexIntegration.snippet
        case .gemini: WrapperIntegration.snippet(for: .gemini)
        case .grok: WrapperIntegration.snippet(for: .grok)
        }
    }

    var snippetInstructions: String {
        switch self {
        case .claude: "Merged into ~/.claude/settings.json (Install does this for you). Verify with /hooks inside Claude Code."
        case .codex: "Goes at the top of ~/.codex/config.toml, above any [section]. Install does this for you."
        case .gemini: "Paste into ~/.zshrc (or ~/.bashrc), then open a new shell."
        case .grok: "Paste into ~/.zshrc (or ~/.bashrc), adjusting the command name to your Grok CLI. Then open a new shell."
        }
    }

    func detectStatus() -> ToolStatus {
        switch self {
        case .claude: ClaudeIntegration.status()
        case .codex: CodexIntegration.status()
        case .gemini: WrapperIntegration.status(for: .gemini, fallback: .manualSetup)
        case .grok: WrapperIntegration.status(for: .grok, fallback: .experimental)
        }
    }

    func install() throws -> String {
        switch self {
        case .claude: return try ClaudeIntegration.install()
        case .codex: return try CodexIntegration.install()
        case .gemini, .grok:
            throw LoopaError("\(displayName) is manual setup: copy the snippet into your shell profile.")
        }
    }

    func uninstall() throws -> String {
        switch self {
        case .claude: return try ClaudeIntegration.uninstall()
        case .codex: return try CodexIntegration.uninstall()
        case .gemini, .grok:
            return "Remove the Loopa wrapper function from your shell profile (~/.zshrc or ~/.bashrc)."
        }
    }
}

enum ToolStatus: Equatable {
    case connected
    case notConnected
    case notInstalled
    case stalePath
    case manualSetup
    case experimental
    case invalidConfig

    var label: String {
        switch self {
        case .connected: "Connected"
        case .notConnected: "Not connected"
        case .notInstalled: "Not found"
        case .stalePath: "Needs repair"
        case .manualSetup: "Manual setup"
        case .experimental: "Experimental"
        case .invalidConfig: "Config error"
        }
    }
}

// MARK: - Shared paths

enum IntegrationPaths {
    /// Tests must never touch real user config. LOOPA_TEST_HOME is the
    /// injection point; it wins over everything.
    static var home: String {
        let env = ProcessInfo.processInfo.environment
        return env["LOOPA_TEST_HOME"] ?? env["HOME"] ?? NSHomeDirectory()
    }

    static var claudeSettingsPath: String { home + "/.claude/settings.json" }
    static var codexConfigPath: String { home + "/.codex/config.toml" }
    static var shellProfilePaths: [String] { [home + "/.zshrc", home + "/.bashrc"] }

    static var executablePath: String {
        Bundle.main.executablePath ?? CommandLine.arguments[0]
    }

    static var quotedExecutablePath: String {
        let path = executablePath
        return path.contains(" ") ? "\"\(path)\"" : path
    }

    /// Best-effort "is this tool even on this Mac" check: its config
    /// directory, or its binary in the places CLIs actually land. GUI apps
    /// see a minimal PATH, so this is a directory scan, not `which`. False
    /// negatives are possible — callers must still allow connecting anyway.
    static func toolPresent(binaryNames: [String], configDirs: [String]) -> Bool {
        let fm = FileManager.default
        for dir in configDirs where fm.fileExists(atPath: home + "/" + dir) {
            return true
        }
        let binDirs = [
            "/usr/local/bin", "/opt/homebrew/bin", "/usr/bin",
            home + "/.local/bin", home + "/bin", home + "/.bun/bin",
            home + "/.npm-global/bin", home + "/.volta/bin", home + "/.claude/local",
        ]
        for dir in binDirs {
            for name in binaryNames where fm.isExecutableFile(atPath: dir + "/" + name) {
                return true
            }
        }
        return false
    }

    static func backup(_ path: String) throws -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyyMMdd-HHmmss"
        let base = path + ".loopa-backup-" + f.string(from: Date())
        // Two edits within the same second must not collide.
        var backupPath = base
        var counter = 2
        while FileManager.default.fileExists(atPath: backupPath) {
            backupPath = base + "-\(counter)"
            counter += 1
        }
        try FileManager.default.copyItem(atPath: path, toPath: backupPath)
        return (backupPath as NSString).lastPathComponent
    }
}

// MARK: - Claude Code (JSON hooks in ~/.claude/settings.json)

/// Installs four hooks plus a localhost telemetry config:
///   Stop            → completion            (victory sound + idle stats)
///   Notification    → permission_wait_start (Paused alarm + permission idle)
///   UserPromptSubmit→ work_start            (Working sound + post-ticket idle)
///   PostToolUse     → work_resume           (fallback: a granted tool finished)
///
/// The PRIMARY permission-resolution signal is not a hook at all — hooks fire
/// before the prompt (PreToolUse) or after the tool finishes (PostToolUse),
/// never at the click. Claude's `claude_code.tool_decision` OpenTelemetry
/// event fires the instant the user clicks Allow / No. Connect/Repair points
/// Claude's OTLP *logs* exporter at Loopa's localhost receiver (see
/// `configureTelemetry`); PostToolUse stays as a fallback for when telemetry
/// can't be configured. No tool input is transmitted — telemetry is logs-only
/// with every OTEL_LOG_* content option left off, and hooks pass only the
/// event name (the JSON payload stays on stdin, which `loopa trigger` ignores).
enum ClaudeIntegration {
    static let hookSpecs: [(hookKey: String, args: String)] = [
        ("Stop", "trigger --event Stop --source claude"),
        ("Notification", "trigger --event Notification --source claude --type permission_wait_start"),
        ("UserPromptSubmit", "trigger --event UserPromptSubmit --source claude --type work_start"),
        ("PostToolUse", "trigger --event PostToolUse --source claude --type work_resume"),
    ]

    /// Logs-only OTel config that routes `tool_decision` to Loopa's localhost
    /// receiver. No content options are set, so prompts/code/tool inputs never
    /// leave Claude.
    static var telemetryEnv: [String: String] {
        [
            "CLAUDE_CODE_ENABLE_TELEMETRY": "1",
            "OTEL_LOGS_EXPORTER": "otlp",
            "OTEL_METRICS_EXPORTER": "none",
            "OTEL_TRACES_EXPORTER": "none",
            "OTEL_EXPORTER_OTLP_PROTOCOL": "http/json",
            "OTEL_EXPORTER_OTLP_COMPRESSION": "none",
            "OTEL_EXPORTER_OTLP_LOGS_ENDPOINT": OTelReceiver.logsEndpoint,
            "OTEL_LOGS_EXPORT_INTERVAL": "1000",
        ]
    }

    static func command(for args: String) -> String {
        "\(IntegrationPaths.quotedExecutablePath) \(args)"
    }

    static var snippetObject: [String: Any] {
        var hooks: [String: Any] = [:]
        for spec in hookSpecs {
            hooks[spec.hookKey] = [["hooks": [["type": "command", "command": command(for: spec.args)]]]]
        }
        return ["hooks": hooks]
    }

    static var snippet: String {
        guard let data = try? JSONSerialization.data(withJSONObject: snippetObject, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else { return "{}" }
        return text
    }

    /// Any loopa trigger counts as ours — including v0.1/v0.2 commands, which
    /// Install/Update upgrades in place.
    static func isLoopaCommand(_ cmd: String) -> Bool {
        cmd.contains("loopa") && cmd.contains("trigger")
    }

    /// The tool exists on this Mac but Loopa's hooks aren't in its config —
    /// or the tool itself isn't detectable at all.
    private static func absentStatus() -> ToolStatus {
        IntegrationPaths.toolPresent(binaryNames: ["claude"], configDirs: [".claude"])
            ? .notConnected : .notInstalled
    }

    static func status() -> ToolStatus {
        let path = IntegrationPaths.claudeSettingsPath
        guard let raw = try? Data(contentsOf: URL(fileURLWithPath: path)), !raw.isEmpty else {
            return absentStatus()
        }
        guard let root = try? JSONSerialization.jsonObject(with: raw) as? [String: Any],
              let hooks = root["hooks"] as? [String: Any] else {
            return (try? JSONSerialization.jsonObject(with: raw)) == nil ? .invalidConfig : .notConnected
        }
        var anyLoopa = false
        var allCurrent = true
        for spec in hookSpecs {
            let cmd = loopaCommand(in: hooks, key: spec.hookKey)
            if cmd != nil { anyLoopa = true }
            if cmd != command(for: spec.args) { allCurrent = false }
        }
        if !anyLoopa { return .notConnected }
        // Older installs (Stop only) or a moved binary → Update fixes in place.
        return allCurrent ? .connected : .stalePath
    }

    private static func loopaCommand(in hooks: [String: Any], key: String) -> String? {
        guard let entries = hooks[key] as? [[String: Any]] else { return nil }
        for entry in entries {
            for hook in entry["hooks"] as? [[String: Any]] ?? [] {
                if let cmd = hook["command"] as? String, isLoopaCommand(cmd) { return cmd }
            }
        }
        return nil
    }

    /// Merges all three hooks into settings.json: creates the file if missing,
    /// backs up before modifying, never removes unrelated keys, idempotent,
    /// updates stale Loopa commands in place, refuses invalid JSON.
    static func install() throws -> String {
        let fm = FileManager.default
        let path = IntegrationPaths.claudeSettingsPath
        let url = URL(fileURLWithPath: path)
        let exists = fm.fileExists(atPath: path)

        var root: [String: Any] = [:]
        if exists {
            let raw = try Data(contentsOf: url)
            if !raw.isEmpty {
                guard let parsed = try? JSONSerialization.jsonObject(with: raw) as? [String: Any] else {
                    throw LoopaError("~/.claude/settings.json isn't valid JSON — not touching it. Paste the snippet manually instead.")
                }
                root = parsed
            }
        }

        if root["hooks"] != nil, !(root["hooks"] is [String: Any]) {
            throw LoopaError("The \"hooks\" key in settings.json has an unexpected shape — paste the snippet manually instead.")
        }
        var hooks = root["hooks"] as? [String: Any] ?? [:]
        var changed = false

        for spec in hookSpecs {
            if hooks[spec.hookKey] != nil, !(hooks[spec.hookKey] is [[String: Any]]) {
                throw LoopaError("The hooks.\(spec.hookKey) entry has an unexpected shape — paste the snippet manually instead.")
            }
            var entries = hooks[spec.hookKey] as? [[String: Any]] ?? []
            let wanted = command(for: spec.args)

            var found = false
            outer: for (i, entry) in entries.enumerated() {
                guard let inner = entry["hooks"] as? [[String: Any]] else { continue }
                for (j, hook) in inner.enumerated() {
                    if let cmd = hook["command"] as? String, isLoopaCommand(cmd) {
                        found = true
                        if cmd != wanted {
                            var inner = inner
                            inner[j]["command"] = wanted
                            entries[i]["hooks"] = inner
                            changed = true
                        }
                        break outer
                    }
                }
            }
            if !found {
                entries.append(["hooks": [["type": "command", "command": wanted]]])
                changed = true
            }
            hooks[spec.hookKey] = entries
        }

        // Point Claude's OTLP logs at Loopa's localhost receiver so
        // tool_decision stops the Paused alarm at the click — coexistence-safe.
        let telemetry = configureTelemetry(&root)

        guard changed || telemetry.changed else {
            return "Claude hooks and telemetry already configured. \(telemetry.note)"
        }

        var backupNote = ""
        if exists {
            backupNote = " Backup saved to \(try IntegrationPaths.backup(path))."
        } else {
            try fm.createDirectory(atPath: IntegrationPaths.home + "/.claude", withIntermediateDirectories: true)
        }
        root["hooks"] = hooks
        let raw = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        try raw.write(to: url, options: .atomic)
        return "Installed \(hookSpecs.count) Claude hooks (Stop, Notification, UserPromptSubmit, PostToolUse). \(telemetry.note) Run /hooks inside Claude Code to verify.\(backupNote)"
    }

    /// Points Claude's OTLP *logs* exporter at Loopa's localhost receiver so
    /// `tool_decision` resolves the Paused alarm at the Allow/No click.
    /// Coexistence-safe: if a managed policy or the user already directs
    /// telemetry somewhere else, Loopa leaves it and relies on the PostToolUse
    /// fallback. Mutates `root["env"]`; returns whether it changed + a note.
    static func configureTelemetry(_ root: inout [String: Any]) -> (changed: Bool, note: String) {
        if FileManager.default.fileExists(atPath: IntegrationPaths.home + "/.claude/managed-settings.json") {
            return (false, "A managed policy owns telemetry, so Loopa left it alone (using the PostToolUse fallback).")
        }
        if root["env"] != nil, !(root["env"] is [String: Any]) {
            return (false, "Your settings.json \"env\" has an unexpected shape, so Loopa left telemetry alone (using the PostToolUse fallback).")
        }
        var env = root["env"] as? [String: Any] ?? [:]
        if (env["OTEL_EXPORTER_OTLP_LOGS_ENDPOINT"] as? String) == OTelReceiver.logsEndpoint,
           (env["CLAUDE_CODE_ENABLE_TELEMETRY"] as? String) == "1" {
            return (false, "Telemetry already routes permission decisions to Loopa.")
        }
        if hasForeignTelemetry(env) {
            return (false, "You already have OpenTelemetry configured, so Loopa won't redirect it (using the PostToolUse fallback).")
        }
        for (key, value) in telemetryEnv { env[key] = value }
        root["env"] = env
        return (true, "Routed Claude's permission decisions to Loopa (localhost only, logs-only, no prompt/code/tool content).")
    }

    /// True when the env already aims telemetry at a destination that isn't
    /// Loopa's loopback receiver.
    static func hasForeignTelemetry(_ env: [String: Any]) -> Bool {
        let telemetryOn = env["CLAUDE_CODE_ENABLE_TELEMETRY"] != nil
        let endpoint = (env["OTEL_EXPORTER_OTLP_LOGS_ENDPOINT"] as? String)
            ?? (env["OTEL_EXPORTER_OTLP_ENDPOINT"] as? String)
        let pointsAtLoopa = endpoint?.contains("127.0.0.1:\(OTelReceiver.port)") == true
        if telemetryOn, !pointsAtLoopa { return true }
        if let endpoint, !endpoint.isEmpty, !pointsAtLoopa { return true }
        return false
    }

    /// Removes Loopa's commands from every hook event key. Unrelated hooks
    /// and settings stay put.
    static func uninstall() throws -> String {
        let fm = FileManager.default
        let path = IntegrationPaths.claudeSettingsPath
        let url = URL(fileURLWithPath: path)
        guard fm.fileExists(atPath: path) else {
            return "No Claude settings file — nothing to remove."
        }
        let raw = try Data(contentsOf: url)
        guard var root = try? JSONSerialization.jsonObject(with: raw) as? [String: Any] else {
            throw LoopaError("~/.claude/settings.json isn't valid JSON — remove the Loopa entries manually.")
        }
        var removedAny = false
        if var hooks = root["hooks"] as? [String: Any] {
            for key in Array(hooks.keys) {
                guard var entries = hooks[key] as? [[String: Any]] else { continue }
                entries = entries.compactMap { entry in
                    guard var inner = entry["hooks"] as? [[String: Any]] else { return entry }
                    let before = inner.count
                    inner.removeAll { hook in
                        (hook["command"] as? String).map(isLoopaCommand) == true
                    }
                    let removedHere = inner.count != before
                    if removedHere { removedAny = true }
                    if removedHere, inner.isEmpty { return nil }
                    var entry = entry
                    entry["hooks"] = inner
                    return entry
                }
                if entries.isEmpty {
                    hooks.removeValue(forKey: key)
                } else {
                    hooks[key] = entries
                }
            }
            if hooks.isEmpty { root.removeValue(forKey: "hooks") } else { root["hooks"] = hooks }
        }

        // Also remove Loopa's telemetry env (only when it points at Loopa) so
        // Uninstall leaves no dangling config behind. A user's own telemetry
        // (a foreign endpoint) is left untouched.
        var removedTelemetry = false
        if var env = root["env"] as? [String: Any],
           (env["OTEL_EXPORTER_OTLP_LOGS_ENDPOINT"] as? String) == OTelReceiver.logsEndpoint {
            for key in telemetryEnv.keys { env.removeValue(forKey: key) }
            if env.isEmpty { root.removeValue(forKey: "env") } else { root["env"] = env }
            removedTelemetry = true
        }

        guard removedAny || removedTelemetry else {
            return "No Loopa hooks or telemetry found in ~/.claude/settings.json."
        }
        let backupNote = " Backup saved to \(try IntegrationPaths.backup(path))."
        let out = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        try out.write(to: url, options: .atomic)
        return "Removed Loopa's Claude hooks\(removedTelemetry ? " and telemetry config" : "").\(backupNote)"
    }
}

// MARK: - Codex (notify key in ~/.codex/config.toml)

/// Codex runs the notify program with a JSON payload appended as the last
/// argument; `loopa trigger` ignores arguments it doesn't know, so the plain
/// trigger command works directly.
enum CodexIntegration {
    static let marker = "# Loopa: victory sound when a Codex turn completes"

    static var notifyLine: String {
        let args = [IntegrationPaths.executablePath, "trigger", "--event", "AgentTurnComplete", "--source", "codex"]
        return "notify = [" + args.map(tomlString).joined(separator: ", ") + "]"
    }

    static var snippet: String {
        marker + "\n" + notifyLine
    }

    private static func tomlString(_ s: String) -> String {
        "\"" + s
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"") + "\""
    }

    private static func isNotifyLine(_ line: String) -> Bool {
        let squeezed = line.replacingOccurrences(of: " ", with: "").replacingOccurrences(of: "\t", with: "")
        return squeezed.hasPrefix("notify=")
    }

    static func status() -> ToolStatus {
        guard let text = try? String(contentsOfFile: IntegrationPaths.codexConfigPath, encoding: .utf8) else {
            return IntegrationPaths.toolPresent(binaryNames: ["codex"], configDirs: [".codex"])
                ? .notConnected : .notInstalled
        }
        guard let line = text.components(separatedBy: "\n").first(where: isNotifyLine) else {
            return .notConnected
        }
        guard line.lowercased().contains("loopa") else {
            // Someone else's notify command — we won't touch it.
            return .manualSetup
        }
        return line.trimmingCharacters(in: .whitespaces) == notifyLine ? .connected : .stalePath
    }

    /// Line-based edit instead of a TOML parser: the notify key is inserted at
    /// the very top of the file, which is always valid TOML (top-level keys
    /// must precede any [section]). An existing non-Loopa notify command is
    /// never overwritten.
    static func install() throws -> String {
        let fm = FileManager.default
        let path = IntegrationPaths.codexConfigPath

        guard fm.fileExists(atPath: path) else {
            try fm.createDirectory(atPath: IntegrationPaths.home + "/.codex", withIntermediateDirectories: true)
            try (snippet + "\n").write(toFile: path, atomically: true, encoding: .utf8)
            return "Created ~/.codex/config.toml with the Loopa notify hook."
        }

        let text = try String(contentsOfFile: path, encoding: .utf8)
        var lines = text.components(separatedBy: "\n")

        if let i = lines.firstIndex(where: isNotifyLine) {
            if lines[i].trimmingCharacters(in: .whitespaces) == notifyLine {
                return "Codex hook already installed in ~/.codex/config.toml."
            }
            guard lines[i].lowercased().contains("loopa") else {
                throw LoopaError("~/.codex/config.toml already has a notify command that isn't Loopa's. Combine them manually — Loopa won't overwrite it.")
            }
            let backupNote = " Backup saved to \(try IntegrationPaths.backup(path))."
            lines[i] = notifyLine
            try lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
            return "Updated the Loopa notify hook to this binary.\(backupNote)"
        }

        let backupNote = " Backup saved to \(try IntegrationPaths.backup(path))."
        lines.insert(contentsOf: [marker, notifyLine, ""], at: 0)
        try lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
        return "Codex hook installed.\(backupNote)"
    }

    static func uninstall() throws -> String {
        let fm = FileManager.default
        let path = IntegrationPaths.codexConfigPath
        guard fm.fileExists(atPath: path) else {
            return "No Codex config file — nothing to remove."
        }
        let text = try String(contentsOfFile: path, encoding: .utf8)
        var lines = text.components(separatedBy: "\n")
        guard let i = lines.firstIndex(where: { isNotifyLine($0) && $0.lowercased().contains("loopa") }) else {
            return "No Loopa notify entry found in ~/.codex/config.toml."
        }
        let backupNote = " Backup saved to \(try IntegrationPaths.backup(path))."
        lines.remove(at: i)
        if i > 0, lines[i - 1].trimmingCharacters(in: .whitespaces).hasPrefix("#"),
           lines[i - 1].contains("Loopa") {
            lines.remove(at: i - 1)
        }
        try lines.joined(separator: "\n").write(toFile: path, atomically: true, encoding: .utf8)
        return "Removed the Loopa notify hook from Codex config.\(backupNote)"
    }
}

// MARK: - Gemini CLI & Grok (shell wrapper, manual setup)

/// Neither tool has a hook API Loopa can safely edit, so these are honest
/// shell wrappers: the sound fires when the CLI process exits.
enum WrapperIntegration {
    static func snippet(for tool: Tool) -> String {
        let cmd = tool == .grok ? "grok" : "gemini"
        let note = tool == .grok
            ? "victory sound when a Grok CLI run ends (experimental)"
            : "victory sound when a Gemini CLI run ends"
        return """
        # Loopa: \(note)
        \(cmd)() { command \(cmd) "$@"; \(IntegrationPaths.quotedExecutablePath) trigger --event \(tool.eventName) --source \(tool.source); }
        """
    }

    /// Real detection: scan shell profiles for the wrapper. No profile match
    /// means the fallback status, never a fake "Connected".
    static func status(for tool: Tool, fallback: ToolStatus) -> ToolStatus {
        let needle = "trigger --event \(tool.eventName) --source \(tool.source)"
        for profile in IntegrationPaths.shellProfilePaths {
            guard let text = try? String(contentsOfFile: profile, encoding: .utf8) else { continue }
            for line in text.components(separatedBy: "\n") where line.contains(needle) {
                return line.contains(IntegrationPaths.executablePath) ? .connected : .stalePath
            }
        }
        if tool == .gemini,
           !IntegrationPaths.toolPresent(binaryNames: ["gemini"], configDirs: [".gemini"]) {
            return .notInstalled
        }
        return fallback
    }
}
