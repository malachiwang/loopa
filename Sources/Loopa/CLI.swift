import Foundation

/// The same binary doubles as the CLI: `loopa trigger|stop|status|volume`.
/// Commands talk to the running menu-bar app over the local socket and fall
/// back to on-disk state when the app is closed.
enum CLI {
    static let knownCommands: Set<String> = [
        "trigger", "stop", "status", "volume", "install-hook",
        "help", "--help", "-h", "version", "--version",
    ]

    static func run(_ args: [String]) -> Never {
        switch args[0] {
        case "help", "--help", "-h":
            printHelp()
            exit(0)
        case "version", "--version":
            print("loopa 0.1.0")
            exit(0)
        case "trigger":
            trigger(Array(args.dropFirst()))
        case "stop":
            stop()
        case "status":
            status()
        case "volume":
            volume(Array(args.dropFirst()))
        case "install-hook":
            installHook()
        default:
            printHelp()
            exit(64)
        }
    }

    static func printHelp() {
        print("""
        Loopa — the reverse Strava for engineers.

        Usage:
          loopa                          Launch the menu-bar app
          loopa trigger [--event Stop]   Count a finished ticket; start/continue the victory music
          loopa stop                     Stop playback (saves the resume position)
          loopa status                   Show session stats
          loopa volume <0-100>           Set playback volume
          loopa install-hook             Add the Stop hook to ~/.claude/settings.json (with backup)
          loopa help                     Show this help

        Claude Code hook (Stop event recommended):
          Copy the snippet from the Loopa menu-bar popover into ~/.claude/settings.json,
          then run /hooks inside Claude Code to verify.
        """)
    }

    private static func trigger(_ rest: [String]) -> Never {
        var event = "Stop"
        var i = 0
        while i < rest.count {
            if rest[i] == "--event", i + 1 < rest.count {
                event = rest[i + 1]
                i += 2
            } else {
                i += 1
            }
        }
        if let reply = LoopaIPC.send(["command": "trigger", "event": event]) {
            print(reply["message"] as? String ?? "Triggered.")
            exit(0)
        }
        Persistence.recordPendingTrigger()
        print("Loopa isn't running — this finished ticket was recorded as pending.")
        print("Open Loopa (run `loopa` with no arguments, or open Loopa.app) to count it and start the victory music.")
        exit(0)
    }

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
            FileHandle.standardError.write(Data("Usage: loopa volume <0-100>\n".utf8))
            exit(64)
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

    private static func installHook() -> Never {
        do {
            print(try HookInstaller.installHook())
            exit(0)
        } catch {
            FileHandle.standardError.write(Data("Install failed: \(error.localizedDescription)\n".utf8))
            exit(1)
        }
    }

    private static func status() -> Never {
        if let reply = LoopaIPC.send(["command": "status"]) {
            printStatus(reply, running: true)
            exit(0)
        }
        let data = Persistence.loadData()
        printStatus([
            "state": data.config.selectedSongPath == nil ? "No sound selected" : "Stopped",
            "sound": data.config.selectedSongLabel ?? "",
            "tickets": data.session.ticketsCompleted,
            "loops": data.session.loopsCompleted,
            "playSeconds": data.session.totalPlaySeconds,
            "volume": data.config.volume,
            "resumePosition": data.session.savedResumePosition,
            "sessionStartedAt": ISO8601DateFormatter().string(from: data.session.sessionStartedAt),
        ], running: false)
        let pending = Persistence.pendingTriggerCount()
        if pending > 0 {
            print("Pending triggers:  \(pending) (counted when Loopa next opens)")
        }
        exit(0)
    }

    private static func printStatus(_ p: [String: Any], running: Bool) {
        let sound = (p["sound"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "none"
        print("Loopa — the reverse Strava for engineers")
        print("App running:       \(running ? "yes" : "no (stats read from disk)")")
        print("State:             \(p["state"] as? String ?? "?")")
        print("Current sound:     \(sound)")
        print("Tickets completed: \(p["tickets"] as? Int ?? 0)")
        print("Loops finished:    \(p["loops"] as? Int ?? 0)")
        print("Victory noise:     \(Format.duration(p["playSeconds"] as? Double ?? 0))")
        print("Volume:            \(Int(p["volume"] as? Double ?? 0))")
        print("Resume position:   \(Format.duration(p["resumePosition"] as? Double ?? 0))")
        if let started = p["sessionStartedAt"] as? String {
            print("Session started:   \(started)")
        }
    }
}
