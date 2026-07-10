import AppKit
import Foundation

/// The same binary doubles as the CLI. Commands talk to the running menu-bar
/// app over the local socket and fall back to on-disk state when it's closed.
enum CLI {
    static let knownCommands: Set<String> = [
        "trigger", "stop", "status", "volume", "mode", "goal",
        "install-hook", "uninstall-hook", "copy-hook", "test-hook",
        "signin", "signout", "sync",
        "help", "--help", "-h", "version", "--version",
    ]

    static func run(_ args: [String]) -> Never {
        switch args[0] {
        case "help", "--help", "-h":
            printHelp()
            exit(0)
        case "version", "--version":
            print("loopa 0.4.0")
            exit(0)
        case "trigger":
            trigger(Array(args.dropFirst()))
        case "stop":
            stop()
        case "status":
            status()
        case "volume":
            volume(Array(args.dropFirst()))
        case "mode":
            mode(Array(args.dropFirst()))
        case "goal":
            goal(Array(args.dropFirst()))
        case "install-hook":
            installHook(Array(args.dropFirst()))
        case "uninstall-hook":
            uninstallHook(Array(args.dropFirst()))
        case "copy-hook":
            copyHook(Array(args.dropFirst()))
        case "test-hook":
            testHook(Array(args.dropFirst()))
        case "signin":
            signIn(Array(args.dropFirst()))
        case "signout":
            signOut()
        case "sync":
            sync()
        default:
            printHelp()
            exit(64)
        }
    }

    static func printHelp() {
        print("""
        Loopa — reverse Strava for engineers.

        Usage:
          loopa                                Launch the menu-bar app
          loopa trigger [--event E] [--source S] [--type T]
                                               Report an agent signal. Types: completion (default),
                                               work_start, permission_wait_start, permission_wait_end,
                                               work_end. Sources: claude, codex, gemini, grok, manual.
                                               Default event: Stop. Default source: claude for
                                               event Stop (matches v0.1 hooks), otherwise manual.
          loopa stop                           Stop playback (saves the resume position)
          loopa status                         Session stats, idle stats, source breakdown, hook + sync status
          loopa volume <0-100>                 Set playback volume
          loopa mode <completion|reverse|permissionAlarm>
                                               Set the playback mode
          loopa goal <n|off>                   Set a session ticket goal (a ritual, not a manager)
          loopa install-hook [--tool claude|codex]
                                               Install the hook (backs up config first)
          loopa uninstall-hook --tool claude|codex
                                               Remove only Loopa's hook (backs up config first)
          loopa copy-hook --tool claude|codex|gemini|grok
                                               Print the setup snippet and copy it to the clipboard
          loopa test-hook --tool claude|codex|gemini|grok
                                               Fire a test trigger for that tool (never edits config)
          loopa signin --server URL --token TOKEN
                                               Connect a website account (get the token at /settings)
          loopa signout                        Disconnect the account (local app keeps working)
          loopa sync                           Push unsynced completion events to the website
          loopa help                           Show this help

        Loopa never uploads code, prompts, repo contents, file paths, or audio.
        """)
    }

    // MARK: - Trigger

    private static func trigger(_ rest: [String]) -> Never {
        let event = value(of: "--event", in: rest) ?? "Stop"
        let source = EventSource.normalize(
            value(of: "--source", in: rest) ?? EventSource.defaultSource(forEvent: event)
        )
        let type = EventType.normalize(value(of: "--type", in: rest))
        if let reply = LoopaIPC.send(["command": "trigger", "event": event, "source": source, "type": type.rawValue]) {
            print(reply["message"] as? String ?? "Triggered.")
            exit(0)
        }
        Persistence.recordPendingTrigger(event: event, source: source, type: type.rawValue)
        if type == .completion {
            print("Loopa isn't running — this \(source) completion was recorded as pending.")
            print("Open Loopa (run `loopa` with no arguments, or open Loopa.app) to count it and start the victory sound.")
        } else {
            print("Loopa isn't running — the \(source) \(type.rawValue) signal was recorded (no idle timing while closed).")
        }
        exit(0)
    }

    private static func goal(_ rest: [String]) -> Never {
        guard let raw = rest.first, raw == "off" || Int(raw) != nil else {
            fail("Usage: loopa goal <n|off>", code: 64)
        }
        let value: Int? = raw == "off" ? nil : Int(raw)
        if let reply = LoopaIPC.send(["command": "goal", "value": value ?? 0]) {
            print(reply["message"] as? String ?? "Goal set.")
            exit(0)
        }
        var data = Persistence.loadData()
        data.session.goalTickets = value.flatMap { $0 > 0 ? $0 : nil }
        data.session.goalReachedNotified = false
        Persistence.save(data)
        print("Loopa isn't running — goal saved; it will apply next launch.")
        exit(0)
    }

    private static func mode(_ rest: [String]) -> Never {
        guard let raw = rest.first, let mode = PlaybackMode(rawValue: raw) else {
            fail("Usage: loopa mode <completion|reverse|permissionAlarm>", code: 64)
        }
        if let reply = LoopaIPC.send(["command": "mode", "mode": mode.rawValue]) {
            print(reply["message"] as? String ?? "Mode set.")
            exit(0)
        }
        var data = Persistence.loadData()
        data.config.playbackMode = mode
        Persistence.save(data)
        print("Loopa isn't running — playback mode saved (\(mode.label)); it will apply next launch.")
        exit(0)
    }

    // MARK: - Playback / volume

    private static func stop() -> Never {
        if let reply = LoopaIPC.send(["command": "stop"]) {
            print(reply["message"] as? String ?? "Stopped.")
        } else {
            print("Loopa isn't running, so nothing is playing.")
        }
        exit(0)
    }

    private static func volume(_ rest: [String]) -> Never {
        guard let raw = rest.first, let value = Int(raw), (0...100).contains(value) else {
            fail("Usage: loopa volume <0-100>", code: 64)
        }
        if let reply = LoopaIPC.send(["command": "volume", "value": value]) {
            print(reply["message"] as? String ?? "Volume set.")
            exit(0)
        }
        var data = Persistence.loadData()
        data.config.volume = Double(value)
        Persistence.save(data)
        print("Loopa isn't running — volume \(value) saved; it will apply next launch.")
        exit(0)
    }

    // MARK: - Hooks

    private static func parseTool(_ rest: [String], allowed: [Tool], defaultTool: Tool? = nil) -> Tool {
        guard let raw = value(of: "--tool", in: rest) else {
            if let defaultTool { return defaultTool }
            fail("Missing --tool. Expected one of: \(allowed.map(\.rawValue).joined(separator: ", "))", code: 64)
        }
        guard let tool = Tool(rawValue: raw.lowercased()), allowed.contains(tool) else {
            fail("Unknown tool '\(raw)'. Expected one of: \(allowed.map(\.rawValue).joined(separator: ", "))", code: 64)
        }
        return tool
    }

    private static func installHook(_ rest: [String]) -> Never {
        // Bare `loopa install-hook` stays claude for v0.1 compatibility.
        let tool = parseTool(rest, allowed: [.claude, .codex], defaultTool: .claude)
        do {
            print(try tool.install())
            exit(0)
        } catch {
            fail("Install failed: \(error.localizedDescription)", code: 1)
        }
    }

    private static func uninstallHook(_ rest: [String]) -> Never {
        let tool = parseTool(rest, allowed: [.claude, .codex])
        do {
            print(try tool.uninstall())
            exit(0)
        } catch {
            fail("Uninstall failed: \(error.localizedDescription)", code: 1)
        }
    }

    private static func copyHook(_ rest: [String]) -> Never {
        let tool = parseTool(rest, allowed: Tool.allCases)
        let snippet = tool.snippet
        NSPasteboard.general.clearContents()
        let copied = NSPasteboard.general.setString(snippet, forType: .string)
        print(snippet)
        print("")
        print(tool.snippetInstructions)
        print(copied ? "(Copied to clipboard.)" : "(Couldn't reach the clipboard — copy the text above.)")
        exit(0)
    }

    /// Fires a local trigger with the tool's source/event. Never edits config.
    private static func testHook(_ rest: [String]) -> Never {
        let tool = parseTool(rest, allowed: Tool.allCases)
        if let reply = LoopaIPC.send(["command": "trigger", "event": tool.eventName, "source": tool.source]) {
            print("Test trigger sent as \(tool.displayName).")
            print(reply["message"] as? String ?? "")
            exit(0)
        }
        Persistence.recordPendingTrigger(event: tool.eventName, source: tool.source)
        print("Loopa isn't running — the \(tool.displayName) test was recorded as pending. Open Loopa to hear it.")
        exit(0)
    }

    // MARK: - Account & sync

    private static func signIn(_ rest: [String]) -> Never {
        let server = value(of: "--server", in: rest) ?? "http://localhost:3000"
        guard let token = value(of: "--token", in: rest), !token.isEmpty else {
            fail("Usage: loopa signin --server <url> --token <token>\nGet a token from the website's /settings page.", code: 64)
        }
        if let reply = LoopaIPC.send(["command": "signin", "server": server, "token": token]) {
            print(reply["message"] as? String ?? "Done.")
            exit((reply["ok"] as? Bool) == true ? 0 : 1)
        }
        // App not running: validate and write state directly.
        do {
            let username = try SyncClient.validate(serverURL: server, token: token)
            var data = Persistence.loadData()
            data.config.account = AccountInfo(serverURL: server, token: token, username: username)
            Persistence.save(data)
            print("Signed in as @\(username). Completion events will sync once Loopa runs.")
            exit(0)
        } catch {
            fail(error.localizedDescription, code: 1)
        }
    }

    private static func signOut() -> Never {
        if let reply = LoopaIPC.send(["command": "signout"]) {
            print(reply["message"] as? String ?? "Signed out.")
            exit(0)
        }
        var data = Persistence.loadData()
        data.config.account = nil
        Persistence.save(data)
        print("Signed out. Loopa keeps working locally.")
        exit(0)
    }

    private static func sync() -> Never {
        if let reply = LoopaIPC.send(["command": "sync"]) {
            print(reply["message"] as? String ?? "Done.")
            exit((reply["ok"] as? Bool) == true ? 0 : 1)
        }
        // App not running: sync directly from on-disk state.
        let data = Persistence.loadData()
        guard let account = data.config.account else {
            fail("Not signed in. Run: loopa signin --server <url> --token <token>", code: 1)
        }
        var events = Persistence.loadEvents()
        let unsynced = events.filter { $0.syncedAt == nil }
        do {
            let outcome = try SyncClient.sync(account: account, events: unsynced, lifetime: data.lifetime)
            let now = Date()
            for i in events.indices where events[i].syncedAt == nil {
                events[i].syncedAt = now
            }
            Persistence.saveEvents(events)
            print("Synced as @\(account.username): \(outcome.accepted) new event(s), \(outcome.duplicates) already known.")
            exit(0)
        } catch {
            fail("\(error.localizedDescription) Events stay queued locally.", code: 1)
        }
    }

    // MARK: - Status

    private static func status() -> Never {
        if let reply = LoopaIPC.send(["command": "status"]) {
            printStatus(reply, running: true)
            exit(0)
        }
        let data = Persistence.loadData()
        let soundLabel: String
        switch data.config.soundSource {
        case .builtInPing: soundLabel = SoundLibrary.pingLabel
        case .localFile: soundLabel = data.config.selectedSongLabel ?? "No file chosen"
        default: soundLabel = "Unavailable"
        }
        var payload: [String: Any] = [
            "state": "Stopped",
            "sound": soundLabel,
            "soundSource": data.config.soundSource.rawValue,
            "playbackMode": data.config.playbackMode.rawValue,
            "tickets": data.session.ticketsCompleted,
            "loops": data.session.loopsCompleted,
            "playSeconds": data.session.totalPlaySeconds,
            "permissionIdleSeconds": data.session.permissionIdleSeconds,
            "postTicketIdleSeconds": data.session.postTicketIdleSeconds,
            "permissionPrompts": data.session.permissionPrompts,
            "volume": data.config.volume,
            "resumePosition": data.session.savedResumePosition,
            "sessionStartedAt": ISO8601DateFormatter().string(from: data.session.sessionStartedAt),
            "bySource": data.session.completionsBySource,
            "unsynced": Persistence.loadEvents().filter { $0.syncedAt == nil }.count,
        ]
        if let account = data.config.account {
            payload["account"] = ["username": account.username, "server": account.serverURL]
        }
        var hooks: [String: String] = [:]
        for tool in Tool.allCases {
            hooks[tool.rawValue] = tool.detectStatus().label
        }
        payload["hookStatus"] = hooks
        printStatus(payload, running: false)
        let pending = Persistence.loadPendingTriggers()
        if !pending.isEmpty {
            print("Pending triggers:  \(pending.count) (counted when Loopa next opens)")
        }
        exit(0)
    }

    private static func printStatus(_ p: [String: Any], running: Bool) {
        print("Loopa — reverse Strava for engineers")
        print("App running:       \(running ? "yes" : "no (stats read from disk)")")
        print("State:             \(p["state"] as? String ?? "?")")
        let sourceName = (p["soundSource"] as? String) == SoundSourceKind.localFile.rawValue ? "local file" : "built-in"
        print("Current sound:     \(p["sound"] as? String ?? "?") (\(sourceName))")
        if let mode = p["playbackMode"] as? String, let parsed = PlaybackMode(rawValue: mode) {
            print("Playback mode:     \(parsed.label)")
        }
        if let goal = p["goalTickets"] as? Int {
            print("Session goal:      \(p["tickets"] as? Int ?? 0)/\(goal) tickets")
        }
        print("Tickets completed: \(p["tickets"] as? Int ?? 0)")
        print("Loops finished:    \(p["loops"] as? Int ?? 0)")
        print("Victory noise:     \(Format.duration(p["playSeconds"] as? Double ?? 0))")
        let prompts = p["permissionPrompts"] as? Int ?? 0
        print("Permission idle:   \(Format.duration(p["permissionIdleSeconds"] as? Double ?? 0)) across \(prompts) prompt\(prompts == 1 ? "" : "s")")
        print("Post-ticket idle:  \(Format.duration(p["postTicketIdleSeconds"] as? Double ?? 0))")
        print("Volume:            \(Int(p["volume"] as? Double ?? 0))")
        print("Resume position:   \(Format.duration(p["resumePosition"] as? Double ?? 0))")
        if let bySource = p["bySource"] as? [String: Int], !bySource.isEmpty {
            let parts = bySource.sorted { $0.value > $1.value }.map { "\($0.key) \($0.value)" }
            print("By source:         \(parts.joined(separator: " · "))")
        }
        if let account = p["account"] as? [String: Any], let username = account["username"] as? String {
            let unsynced = p["unsynced"] as? Int ?? 0
            print("Account:           @\(username) (\(unsynced) unsynced event\(unsynced == 1 ? "" : "s"))")
        } else {
            print("Account:           signed out (everything stays local)")
        }
        if let hooks = p["hookStatus"] as? [String: String] {
            for tool in Tool.allCases {
                if let label = hooks[tool.rawValue] {
                    print("\(tool.displayName.padding(toLength: 18, withPad: " ", startingAt: 0)) \(label)")
                }
            }
        }
        if let started = p["sessionStartedAt"] as? String {
            print("Session started:   \(started)")
        }
    }

    // MARK: - Helpers

    private static func value(of flag: String, in args: [String]) -> String? {
        guard let i = args.firstIndex(of: flag), i + 1 < args.count else { return nil }
        return args[i + 1]
    }

    private static func fail(_ message: String, code: Int32) -> Never {
        FileHandle.standardError.write(Data((message + "\n").utf8))
        exit(code)
    }
}
