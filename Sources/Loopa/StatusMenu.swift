import AppKit

/// Loopa's primary menu-bar surface: an ordinary NSMenu in the same
/// behavioral category as any normal Mac utility. The menu is rebuilt from
/// live state each time it opens (`menuNeedsUpdate`), and every row is a
/// stock NSMenuItem — material, typography, row height, highlight, checkmarks,
/// dismissal, and accessibility all come from macOS, not from Loopa.
///
/// The menu answers five questions and then gets out of the way: is Loopa
/// working, what happened today, is anything playing (and why), what needs
/// doing right now, and where configuration lives. Everything else is the
/// Settings window's job.
final class StatusMenuController: NSObject, NSMenuDelegate {
    let menu = NSMenu()
    private let appState: AppState
    private let openSettings: (SettingsTab?) -> Void
    /// The recovery step behind the current error item, captured at rebuild.
    private var currentRecovery: RecoveryAction?
    /// The one custom item: a compact Now Playing block with a fixed
    /// footprint. One long-lived instance — rebuilds re-insert it, so slider
    /// state and subscriptions survive menu reopenings.
    private let playerView: PlayerMenuView
    private let playerItem = NSMenuItem()

    init(appState: AppState, openSettings: @escaping (SettingsTab?) -> Void) {
        self.appState = appState
        self.openSettings = openSettings
        playerView = PlayerMenuView(appState: appState)
        playerItem.view = playerView
        super.init()
        menu.delegate = self
        menu.autoenablesItems = false
        rebuild()
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        // Same freshness the popover got on open: re-detect hook configs and
        // drain anything that raced the socket. Both are cheap and idempotent.
        appState.refreshToolStatuses()
        appState.applyPendingTriggers()
        rebuild()
    }

    /// Default-mode timers pause during menu tracking, so the player runs its
    /// own common-modes tick only while the menu is actually visible.
    func menuWillOpen(_ menu: NSMenu) {
        playerView.startUpdating()
    }

    func menuDidClose(_ menu: NSMenu) {
        playerView.stopUpdating()
    }

    // MARK: - Construction

    private func rebuild() {
        menu.removeAllItems()
        currentRecovery = nil

        // The player carries identity, why-it's-playing, scrubber, and
        // transport in one fixed-size block. Stop Music stays an ordinary
        // item below it — always present, disabled when there is nothing to
        // stop, so playback state never moves a single row.
        menu.addItem(playerItem)
        let stop = actionItem("Stop Music", action: #selector(stopMusic))
        stop.isEnabled = appState.isPlaying
        menu.addItem(stop)
        menu.addItem(.separator())

        // Status: one plain sentence, then today's damage if there is any.
        menu.addItem(infoItem(statusLine))
        let today = appState.todayStats()
        if today.tickets > 0 {
            menu.addItem(infoItem(todayLine(tickets: today.tickets)))
        }
        if let error = appState.lastError {
            let item = infoItem(Self.compact(error))
            item.toolTip = error // the full sentence survives truncation
            menu.addItem(item)
            if let action = appState.lastErrorAction {
                currentRecovery = action
                menu.addItem(actionItem(action.buttonLabel, action: #selector(runRecovery)))
            }
        } else if installedAgents == 0 {
            menu.addItem(actionItem("Connect an Agent…", action: #selector(openAgentsSettings)))
        }
        menu.addItem(.separator())

        // The one genuinely daily control set: which agent states make sound.
        // Native checked items in a submenu — muting Working chatter during a
        // call should not require opening Settings.
        let playFor = NSMenuItem(title: "Play Sound For", action: nil, keyEquivalent: "")
        let submenu = NSMenu()
        submenu.autoenablesItems = false
        for state in AgentSoundState.allCases {
            let item = NSMenuItem(title: state.label, action: #selector(toggleSoundState(_:)), keyEquivalent: "")
            item.target = self
            item.state = appState.data.config.sound(for: state).enabled ? .on : .off
            item.representedObject = state.rawValue
            item.toolTip = soundToolTip(for: state)
            submenu.addItem(item)
        }
        playFor.submenu = submenu
        menu.addItem(playFor)
        menu.addItem(.separator())

        let settings = actionItem("Settings…", action: #selector(openGeneralSettings), keyEquivalent: ",")
        menu.addItem(settings)
        menu.addItem(actionItem("About Loopa", action: #selector(openAboutSettings)))
        menu.addItem(.separator())

        let quit = NSMenuItem(title: "Quit Loopa", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        menu.addItem(quit)
    }

    // MARK: - Lines

    private var installedAgents: Int {
        Tool.widgetTools.filter { appState.toolStatuses[$0] == .connected }.count
    }

    private var verifiedAgents: Int {
        Tool.widgetTools.filter {
            appState.toolStatuses[$0] == .connected && appState.toolLastHeard[$0] != nil
        }.count
    }

    private var statusLine: String {
        if !appState.ipcAvailable { return "Event channel failed — quit and reopen Loopa" }
        if installedAgents == 0 { return "No agents connected" }
        if verifiedAgents == 0 { return "Waiting for the first agent event" }
        return "Listening · \(verifiedAgents) agent\(verifiedAgents == 1 ? "" : "s")"
    }

    private func todayLine(tickets: Int) -> String {
        var line = "Today: \(tickets) ticket\(tickets == 1 ? "" : "s")"
        if appState.displayedPlaySeconds > 0 {
            line += " · \(Format.duration(appState.displayedPlaySeconds)) of victory noise"
        }
        return line
    }

    private func soundToolTip(for state: AgentSoundState) -> String {
        if let issue = appState.soundIssue(for: state) { return issue }
        var setting = appState.data.config.sound(for: state)
        setting.enabled = true
        return "\(Soundboard.summary(for: setting)) — \(state.supportNote)"
    }

    /// Menu rows don't wrap; keep the first sentence and put the rest in the
    /// tooltip.
    private static func compact(_ message: String, limit: Int = 60) -> String {
        let sentence = message.components(separatedBy: ". ").first ?? message
        guard sentence.count > limit else { return sentence }
        return String(sentence.prefix(limit)).trimmingCharacters(in: .whitespaces) + "…"
    }

    // MARK: - Item helpers

    /// Disabled informational row — standard macOS grammar for status text.
    private func infoItem(_ title: String) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.isEnabled = false
        return item
    }

    private func actionItem(_ title: String, action: Selector, keyEquivalent: String = "") -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: keyEquivalent)
        item.target = self
        return item
    }

    // MARK: - Actions

    @objc private func stopMusic() {
        appState.stopPlayback(reason: "menu")
    }

    @objc private func runRecovery() {
        if let action = currentRecovery {
            appState.perform(action)
        }
    }

    @objc private func toggleSoundState(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let state = AgentSoundState(rawValue: raw) else { return }
        appState.updateSound(for: state) { $0.enabled.toggle() }
    }

    @objc private func openGeneralSettings() {
        openSettings(nil)
    }

    @objc private func openAgentsSettings() {
        openSettings(.agents)
    }

    @objc private func openAboutSettings() {
        openSettings(.about)
    }
}
