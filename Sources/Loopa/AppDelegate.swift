import AppKit
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var statusMenu: StatusMenuController!
    private var appState: AppState!
    private var settings: SettingsWindowController?
    private let server = SocketServer()
    private let otel = OTelReceiver()
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        NSApp.mainMenu = Self.makeMainMenu(delegate: self)
        appState = AppState()
        statusMenu = StatusMenuController(appState: appState) { [weak self] tab in
            self?.openSettings(tab: tab)
        }

        // An ordinary status item: template icon, and the native menu opens
        // on any click — no action handler, no popover, nothing custom.
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        statusItem.button?.image = Self.icon(playing: appState.isPlaying)
        statusItem.button?.toolTip = "Loopa — reverse Strava for engineers"
        statusItem.menu = statusMenu.menu

        appState.$isPlaying
            .receive(on: DispatchQueue.main)
            .sink { [weak self] playing in
                self?.statusItem.button?.image = Self.icon(playing: playing)
            }
            .store(in: &cancellables)

        // A second launch (bare binary or `open Loopa.app`) reveals the app
        // by opening its menu at the status item. Async on purpose: menu
        // tracking blocks, and the IPC reply must go out first.
        appState.onReveal = { [weak self] in
            DispatchQueue.main.async { self?.revealMenu() }
        }
        // Configuration lives in a real Settings window; every "open
        // settings" affordance routes through here.
        appState.openSettings = { [weak self] tab in self?.openSettings(tab: tab) }
        // Honest visibility answer for diagnostics: a full menu bar (or a
        // full-screen space) can hide the status item while Loopa still runs.
        appState.isStatusItemVisible = { [weak self] in
            self?.statusItem?.button?.window?.occlusionState.contains(.visible) == true
        }

        let listening = server.start(path: Persistence.socketURL.path) { [weak self] request in
            guard let state = self?.appState else {
                return ["ok": false, "message": "Loopa is still starting up."]
            }
            return state.handleIPC(request)
        }
        if !listening {
            appState.reportIPCFailure()
        }
        // The tool_decision OTel listener: Claude posts permission decisions
        // to this localhost-only endpoint the instant the user clicks Allow /
        // No — the primary, prompt permission-resolution signal.
        let otelUp = otel.start { [weak self] decision in
            self?.appState.handleToolDecision(decision)
        }
        appState.otelReceiving = otelUp
        if !otelUp {
            Persistence.logEvent("otel", detail: "receiver could not bind 127.0.0.1:\(OTelReceiver.port) — using hook fallback")
        }

        // Only after the socket is live: anything hooks recorded while Loopa
        // was closed (or between processes) gets counted exactly once here.
        appState.applyPendingTriggers()
        Persistence.logEvent("app-launched", detail: listening ? nil : "IPC socket failed")

        // Waking from sleep can strand state: recheck hooks and drain any
        // trigger that raced the sleep window.
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            self?.appState.handleWake()
        }

        // First run: open Settings on the Agents pane — connecting an agent
        // is the one step Loopa can't default for the user. The menu-bar menu
        // needs no tour.
        if appState.data.config.onboardingCompleted == false {
            appState.completeOnboarding()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { [weak self] in
                self?.openSettings(tab: .agents)
            }
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        appState?.prepareForTermination()
        server.stop()
        otel.stop()
    }

    /// Launch Services routes a re-open of the packaged app here instead of
    /// starting a second process — pop the menu so the user finds Loopa.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        DispatchQueue.main.async { [weak self] in self?.revealMenu() }
        return false
    }

    // MARK: - Main menu (key equivalents)

    /// An accessory app shows no menu bar of its own, but a main menu still
    /// routes key equivalents to whichever Loopa window is key: ⌘, opens
    /// Settings, ⌘W closes it, ⌘Q quits, and the Edit menu gives every text
    /// field working ⌘C/⌘V/⌘A — table stakes for native text entry.
    private static func makeMainMenu(delegate: AppDelegate) -> NSMenu {
        let main = NSMenu()

        let appMenu = NSMenu()
        let about = NSMenuItem(title: "About Loopa", action: #selector(showAbout), keyEquivalent: "")
        about.target = delegate
        appMenu.addItem(about)
        appMenu.addItem(.separator())
        let settings = NSMenuItem(title: "Settings…", action: #selector(showSettings), keyEquivalent: ",")
        settings.target = delegate
        appMenu.addItem(settings)
        appMenu.addItem(.separator())
        appMenu.addItem(NSMenuItem(title: "Quit Loopa", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        let appItem = NSMenuItem()
        appItem.submenu = appMenu
        main.addItem(appItem)

        let edit = NSMenu(title: "Edit")
        edit.addItem(NSMenuItem(title: "Undo", action: Selector(("undo:")), keyEquivalent: "z"))
        edit.addItem(NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "Z"))
        edit.addItem(.separator())
        edit.addItem(NSMenuItem(title: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x"))
        edit.addItem(NSMenuItem(title: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c"))
        edit.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        edit.addItem(NSMenuItem(title: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a"))
        let editItem = NSMenuItem()
        editItem.submenu = edit
        main.addItem(editItem)

        let window = NSMenu(title: "Window")
        window.addItem(NSMenuItem(title: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w"))
        let windowItem = NSMenuItem()
        windowItem.submenu = window
        main.addItem(windowItem)

        return main
    }

    @objc private func showAbout() {
        openSettings(tab: .about)
    }

    @objc private func showSettings() {
        openSettings(tab: nil)
    }

    private func openSettings(tab: SettingsTab?) {
        if settings == nil { settings = SettingsWindowController(appState: appState) }
        settings?.show(tab: tab)
    }

    // MARK: - Status item

    private static func icon(playing: Bool) -> NSImage? {
        let name = playing ? "waveform" : "music.note"
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "Loopa")
        image?.isTemplate = true
        return image
    }

    /// Opens the status-item menu programmatically — the "here I am" gesture
    /// for duplicate launches and dock-less re-opens.
    private func revealMenu() {
        statusItem?.button?.performClick(nil)
    }
}
