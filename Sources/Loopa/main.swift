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
    if LoopaIPC.ping() {
        FileHandle.standardError.write(Data("Loopa is already running — look for the music note in the menu bar.\n".utf8))
        exit(1)
    }
    let app = NSApplication.shared
    let delegate = AppDelegate()
    app.delegate = delegate
    app.run()
}
