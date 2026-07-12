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
            button.toolTip = "Loopa — reverse Strava for engineers"
        }

        let hostingController = NSHostingController(
            rootView: PopoverView().environmentObject(appState!)
        )
        hostingController.sizingOptions = [.preferredContentSize]
        popover.contentViewController = hostingController
        popover.behavior = .transient
        popover.animates = false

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

        // First run: open the widget so onboarding is the first thing seen.
        if appState.data.config.onboardingCompleted == false {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                guard let self, !self.popover.isShown else { return }
                self.showPopover()
            }
        }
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

    private func showPopover() {
        guard let button = statusItem.button else { return }
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
    }

    /// Native NSPopover owns transient/outside-click dismissal. The status
    /// item action only performs the standard shown/hidden toggle.
    @objc private func togglePopover() {
        if popover.isShown {
            popover.performClose(statusItem.button)
        } else {
            showPopover()
        }
    }
}
