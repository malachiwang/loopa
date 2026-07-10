import AppKit
import Combine
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private let popover = NSPopover()
    private var appState: AppState!
    private let server = SocketServer()
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        appState = AppState()

        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = Self.icon(playing: appState.isPlaying)
            button.action = #selector(togglePopover)
            button.target = self
            button.toolTip = "Loopa — the reverse Strava for engineers"
        }

        popover.behavior = .transient
        popover.animates = false
        popover.contentViewController = NSHostingController(
            rootView: PopoverView().environmentObject(appState!)
        )

        appState.$isPlaying
            .receive(on: DispatchQueue.main)
            .sink { [weak self] playing in
                self?.statusItem.button?.image = Self.icon(playing: playing)
            }
            .store(in: &cancellables)

        server.start(path: Persistence.socketURL.path) { [weak self] request in
            guard let state = self?.appState else {
                return ["ok": false, "message": "Loopa is still starting up."]
            }
            return state.handleIPC(request)
        }
        Persistence.logEvent("app-launched")
    }

    func applicationWillTerminate(_ notification: Notification) {
        appState?.prepareForTermination()
        server.stop()
    }

    private static func icon(playing: Bool) -> NSImage? {
        let name = playing ? "waveform" : "music.note"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "Loopa")
        image?.isTemplate = true
        return image
    }

    @objc private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }
}
