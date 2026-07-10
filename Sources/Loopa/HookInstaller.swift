import Foundation

/// Generates the Claude Code hook snippet and can merge it into
/// ~/.claude/settings.json without touching unrelated settings.
enum HookInstaller {
    static var executablePath: String {
        Bundle.main.executablePath ?? CommandLine.arguments[0]
    }

    static var triggerCommand: String {
        let path = executablePath
        let quoted = path.contains(" ") ? "\"\(path)\"" : path
        return "\(quoted) trigger --event Stop"
    }

    // Honor $HOME (NSHomeDirectory ignores it) so tests can redirect writes.
    private static var homeDirectory: String {
        ProcessInfo.processInfo.environment["HOME"] ?? NSHomeDirectory()
    }

    static var settingsPath: String {
        homeDirectory + "/.claude/settings.json"
    }

    static var snippetObject: [String: Any] {
        [
            "hooks": [
                "Stop": [
                    [
                        "hooks": [
                            ["type": "command", "command": triggerCommand]
                        ]
                    ]
                ]
            ]
        ]
    }

    static var snippet: String {
        guard let data = try? JSONSerialization.data(withJSONObject: snippetObject, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8) else {
            return "{}"
        }
        return text
    }

    /// Merges the Stop hook into ~/.claude/settings.json. Creates the file if
    /// missing, backs it up before modifying, and never removes existing keys.
    static func installHook() throws -> String {
        let fm = FileManager.default
        let url = URL(fileURLWithPath: settingsPath)
        let exists = fm.fileExists(atPath: settingsPath)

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
        if hooks["Stop"] != nil, !(hooks["Stop"] is [[String: Any]]) {
            throw LoopaError("The hooks.Stop entry has an unexpected shape — paste the snippet manually instead.")
        }
        var stops = hooks["Stop"] as? [[String: Any]] ?? []

        // Look for an existing Loopa hook so install is idempotent.
        var existingLocation: (entry: Int, hook: Int)?
        outer: for (i, entry) in stops.enumerated() {
            guard let inner = entry["hooks"] as? [[String: Any]] else { continue }
            for (j, hook) in inner.enumerated() {
                if let cmd = hook["command"] as? String, cmd.contains("loopa"), cmd.hasSuffix("trigger --event Stop") {
                    if cmd == triggerCommand {
                        return "Hook already installed in ~/.claude/settings.json."
                    }
                    existingLocation = (i, j)
                    break outer
                }
            }
        }

        var backupNote = ""
        if exists {
            let stampFormatter = DateFormatter()
            stampFormatter.dateFormat = "yyyyMMdd-HHmmss"
            let backupPath = settingsPath + ".loopa-backup-" + stampFormatter.string(from: Date())
            try fm.copyItem(atPath: settingsPath, toPath: backupPath)
            backupNote = " Backup saved to \((backupPath as NSString).lastPathComponent)."
        } else {
            try fm.createDirectory(atPath: homeDirectory + "/.claude", withIntermediateDirectories: true)
        }

        let result: String
        if let loc = existingLocation {
            var inner = stops[loc.entry]["hooks"] as! [[String: Any]]
            inner[loc.hook]["command"] = triggerCommand
            stops[loc.entry]["hooks"] = inner
            result = "Updated the existing Loopa hook to point at this binary.\(backupNote)"
        } else {
            stops.append(["hooks": [["type": "command", "command": triggerCommand]]])
            result = "Hook installed. Run /hooks inside Claude Code to verify.\(backupNote)"
        }

        hooks["Stop"] = stops
        root["hooks"] = hooks
        let raw = try JSONSerialization.data(withJSONObject: root, options: [.prettyPrinted, .sortedKeys])
        try raw.write(to: url, options: .atomic)
        return result
    }
}
