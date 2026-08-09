import AppKit

let arguments = Array(CommandLine.arguments.dropFirst())

if let first = arguments.first, CLI.knownCommands.contains(first) {
    CLI.run(arguments)
} else if let first = arguments.first, !first.hasPrefix("-") {
    FileHandle.standardError.write(Data("loopa: unknown command '\(first)'\n\n".utf8))
    CLI.printHelp()
    exit(64)
} else {
    // No arguments (or launch-services flags): run as the menu-bar app.
    //
    // Exactly one GUI process may own the menu bar. Ownership is an exclusive
    // kernel lock on a file in Application Support: released automatically if
    // the process dies, so a crash can never leave a stale claim the way a
    // socket file can.
    Persistence.ensureDirectory()
    let lockFD = open(Persistence.lockURL.path, O_CREAT | O_RDWR, 0o600)
    if lockFD < 0 || flock(lockFD, LOCK_EX | LOCK_NB) != 0 {
        // Another instance owns the menu bar. Ask it to open its widget so a
        // second launch reveals Loopa instead of silently doing nothing.
        if LoopaIPC.send(["command": "reveal"], timeoutSeconds: 2) != nil {
            FileHandle.standardError.write(Data("Loopa is already running — its menu just opened at the menu-bar music note.\n".utf8))
            exit(0)
        }
        FileHandle.standardError.write(Data("Another Loopa process is running but not responding. Quit it (Activity Monitor → loopa) and relaunch.\n".utf8))
        exit(1)
    }
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
