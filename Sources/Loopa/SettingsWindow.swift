import AppKit
import SwiftUI

// MARK: - Settings tabs

/// Loopa Settings — a standard macOS Settings window (⌘,), the home for
/// everything that is configuration rather than daily use. The status item
/// stays a plain native menu; anything richer lives here, where text fields
/// get real keyboard focus, panes get real space, and macOS conventions
/// (toolbar tabs, Escape/⌘W to close, modeless changes) apply.
enum SettingsTab: String, CaseIterable {
    case general, agents, sounds, account, about

    var label: String {
        switch self {
        case .general: "General"
        case .agents: "Agents"
        case .sounds: "Sounds"
        case .account: "Account"
        case .about: "About"
        }
    }

    var symbol: String {
        switch self {
        case .general: "gearshape"
        case .agents: "terminal"
        case .sounds: "speaker.wave.2"
        case .account: "person.crop.circle"
        case .about: "info.circle"
        }
    }

    /// Grouped Forms are List-backed and have no reliable intrinsic height;
    /// fixed per-pane heights are also how native Settings windows behave.
    var paneHeight: CGFloat {
        switch self {
        case .general: 560
        case .agents: 520
        case .sounds: 560
        case .account: 340
        case .about: 460
        }
    }
}

// MARK: - Window controller

/// AppKit owns the chrome so the window is a *real* Settings window: a
/// `.preference`-style toolbar with tab items, title tracking the active
/// pane, fixed width, only the close button enabled, Escape and ⌘W both
/// closing. SwiftUI owns each pane's content.
final class SettingsWindowController: NSObject, NSToolbarDelegate {
    private let window: NSWindow
    private let hosting: NSHostingController<AnyView>
    private let appState: AppState
    private var tab: SettingsTab = .general

    init(appState: AppState) {
        self.appState = appState
        hosting = NSHostingController(rootView: AnyView(EmptyView()))
        window = SettingsPanelWindow(contentViewController: hosting)
        super.init()

        window.styleMask = [.titled, .closable]
        window.titlebarAppearsTransparent = false
        window.toolbarStyle = .preference
        window.setFrameAutosaveName("LoopaSettings")
        window.isReleasedWhenClosed = false

        let toolbar = NSToolbar(identifier: "LoopaSettingsToolbar")
        toolbar.delegate = self
        toolbar.allowsUserCustomization = false
        toolbar.displayMode = .iconAndLabel
        window.toolbar = toolbar

        select(tab: .general)
    }

    func show(tab: SettingsTab? = nil) {
        if let tab { select(tab: tab) }
        NSApp.activate(ignoringOtherApps: true)
        if !window.isVisible { window.center() }
        window.makeKeyAndOrderFront(nil)
    }

    private func select(tab: SettingsTab) {
        self.tab = tab
        window.toolbar?.selectedItemIdentifier = NSToolbarItem.Identifier(tab.rawValue)
        window.title = tab == .about ? "About Loopa" : tab.label
        hosting.rootView = AnyView(
            SettingsPane(tab: tab)
                .environmentObject(appState)
        )
    }

    @objc private func selectTab(_ sender: NSToolbarItem) {
        guard let next = SettingsTab(rawValue: sender.itemIdentifier.rawValue) else { return }
        select(tab: next)
    }

    // MARK: NSToolbarDelegate

    private var identifiers: [NSToolbarItem.Identifier] {
        SettingsTab.allCases.map { NSToolbarItem.Identifier($0.rawValue) }
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { identifiers }
    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { identifiers }
    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] { identifiers }

    func toolbar(
        _ toolbar: NSToolbar,
        itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        guard let tab = SettingsTab(rawValue: itemIdentifier.rawValue) else { return nil }
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        item.label = tab.label
        item.image = NSImage(systemSymbolName: tab.symbol, accessibilityDescription: tab.label)
        item.target = self
        item.action = #selector(selectTab(_:))
        return item
    }
}

/// Escape closes a Settings window on the Mac; NSWindow doesn't do that by
/// itself.
private final class SettingsPanelWindow: NSWindow {
    override func cancelOperation(_ sender: Any?) {
        performClose(sender)
    }
}

// MARK: - Pane container

/// One fixed-width container per pane. The catalog picker presents as a
/// sheet here (not as popover takeover): sound assignment is configuration,
/// and sheets are how a settings window asks a follow-up question.
private struct SettingsPane: View {
    @EnvironmentObject var appState: AppState
    let tab: SettingsTab

    var body: some View {
        Group {
            switch tab {
            case .general: GeneralSettingsView()
            case .agents: AgentsSettingsView()
            case .sounds: SoundsSettingsView()
            case .account: AccountSettingsView()
            case .about: AboutSettingsView()
            }
        }
        .formStyle(.grouped)
        .frame(width: 560, height: tab.paneHeight)
        .sheet(isPresented: $appState.showCatalogPicker) {
            CatalogPickerView()
        }
    }
}

// MARK: - General

struct GeneralSettingsView: View {
    @EnvironmentObject var appState: AppState
    @StateObject private var launch = LaunchAtLogin()

    var body: some View {
        Form {
            Section {
                if launch.available {
                    Toggle("Launch at login", isOn: Binding(
                        get: { launch.enabled },
                        set: { launch.set($0) }
                    ))
                    if let note = launch.note {
                        Text(note)
                            .font(.callout)
                            .foregroundStyle(Color.signal)
                    }
                } else {
                    LabeledContent("Launch at login") {
                        Text("Needs the packaged app")
                            .foregroundStyle(.secondary)
                    }
                    .help("macOS login items require a real .app bundle — build one with scripts/build-app.sh.")
                }
                Toggle("Desktop notifications", isOn: Binding(
                    get: { appState.data.config.notificationsEnabled },
                    set: { appState.setNotifications($0) }
                ))
            }

            Section("Session") {
                Picker("Ticket goal", selection: Binding(
                    get: { appState.data.session.goalTickets ?? 0 },
                    set: { appState.setSessionGoal($0 == 0 ? nil : $0) }
                )) {
                    Text("No goal").tag(0)
                    ForEach([3, 5, 10, 25], id: \.self) { n in
                        Text("\(n) tickets").tag(n)
                    }
                }
                .help("A ritual, not a manager")
                LabeledContent("Session started") {
                    Text(Format.timeOfDay(appState.data.session.sessionStartedAt))
                        .foregroundStyle(.secondary)
                }
                Button("Reset session") { appState.resetSession() }
            }

            todaySection
        }
    }

    /// The full damage report. The menu shows one summary line; the numbers
    /// live here (and on the dashboard for the signed-in).
    private var todaySection: some View {
        let today = appState.todayStats()
        return Section("Today") {
            LabeledContent("Tickets") {
                Text("\(today.tickets)").foregroundStyle(.secondary).monospacedDigit()
            }
            LabeledContent("Permission idle") {
                Text(Format.duration(today.permissionIdle)).foregroundStyle(.secondary).monospacedDigit()
            }
            LabeledContent("Post-ticket idle") {
                Text(Format.duration(today.postTicketIdle)).foregroundStyle(.secondary).monospacedDigit()
            }
            LabeledContent("Loops (session)") {
                Text("\(appState.data.session.loopsCompleted)").foregroundStyle(.secondary).monospacedDigit()
            }
            LabeledContent("Victory noise (session)") {
                Text(Format.duration(appState.displayedPlaySeconds)).foregroundStyle(.secondary).monospacedDigit()
            }
        }
    }
}

// MARK: - Agents

struct AgentsSettingsView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        Form {
            Section {
                ForEach(Tool.widgetTools, id: \.rawValue) { tool in
                    ToolCard(tool: tool)
                }
            }
        }
        .onAppear { appState.refreshToolStatuses() }
    }
}

// MARK: - Sounds

struct SoundsSettingsView: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject private var spotify = SpotifyAuthManager.shared
    /// nil = still probing (or not connected). Connection alone isn't
    /// readiness; this is whether a device can actually play.
    @State private var ready: Bool?

    var body: some View {
        Form {
            Section {
                ForEach(AgentSoundState.allCases, id: \.rawValue) { state in
                    SoundRow(state: state)
                }
            }

            Section("Volume") {
                HStack(spacing: 8) {
                    Image(systemName: "speaker.fill")
                        .foregroundStyle(.secondary)
                    Slider(value: Binding(
                        get: { appState.data.config.volume },
                        set: { appState.setVolume($0) }
                    ), in: 0...100)
                    Image(systemName: "speaker.wave.3.fill")
                        .foregroundStyle(.secondary)
                    Text("\(Int(appState.data.config.volume))")
                        .font(.callout)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 28, alignment: .trailing)
                }
            }

            Section("Spotify") {
                if spotify.connected {
                    // One line: account + whether playback is actually ready.
                    LabeledContent("Status") {
                        Text(connectedSummary)
                            .foregroundStyle(ready == false ? Color.signal : .secondary)
                            .multilineTextAlignment(.trailing)
                    }
                    Button("Disconnect", role: .destructive) { spotify.disconnect() }
                } else if spotify.connecting {
                    Text("Waiting for Spotify authorization in your browser…")
                        .foregroundStyle(.secondary)
                } else if spotify.needsReconnect {
                    // Reconnect is a recovery action — shown only when broken.
                    LabeledContent("Status") {
                        Text("Needs reconnect").foregroundStyle(Color.signal)
                    }
                    Button("Reconnect Spotify") { Task { await spotify.connect() } }
                } else if spotify.isConfigured {
                    Button("Connect Spotify") { Task { await spotify.connect() } }
                } else {
                    LabeledContent("Status") {
                        Text("Unavailable in this development build").foregroundStyle(.secondary)
                    }
                    Button("Configure in About → Developer") { appState.openSettings?(.about) }
                }
                if let status = spotify.statusMessage, !spotify.connected {
                    Text(status).font(.callout).foregroundStyle(.secondary)
                }
            }
        }
        .task { await refreshReadiness() }
        .onChange(of: spotify.connected) { _ in Task { await refreshReadiness() } }
    }

    /// "Malachi · Ready" / "Malachi · No active device" / "Connected".
    private var connectedSummary: String {
        var parts: [String] = []
        if let name = spotify.accountName, !name.isEmpty { parts.append(name) }
        switch ready {
        case .some(true): parts.append("Ready")
        case .some(false): parts.append("No active device")
        case .none: break
        }
        return parts.isEmpty ? "Connected" : parts.joined(separator: " · ")
    }

    private func refreshReadiness() async {
        guard spotify.connected else { ready = nil; return }
        if (try? await spotify.refreshProfile()) != nil {}
        ready = try? await SpotifyWebAPI.shared.hasAvailableDevice()
    }
}

// MARK: - Account

struct AccountSettingsView: View {
    @EnvironmentObject var appState: AppState
    @State private var serverField = "http://localhost:3000"
    @State private var tokenField = ""
    @State private var busy = false
    @State private var feedback: String?

    var body: some View {
        Form {
            if let account = appState.data.config.account {
                Section {
                    LabeledContent("Signed in as") {
                        Text("@\(account.username)")
                    }
                    HStack {
                        Button("Open Dashboard") { openDashboard(account) }
                        Button(appState.isSyncing ? "Syncing…" : "Sync now") { runSync() }
                            .disabled(appState.isSyncing)
                        Button("Sign out", role: .destructive) { appState.signOut() }
                    }
                } footer: {
                    Text("Stats, badges, and leaderboards live on the dashboard. Sync sends only completion events — never code, prompts, or file paths.")
                        .foregroundStyle(.secondary)
                }
            } else {
                Section {
                    TextField("Server", text: $serverField)
                    SecureField("Token", text: $tokenField)
                    Button(busy ? "Signing in…" : "Sign In") { runSignIn() }
                        .disabled(busy || tokenField.isEmpty)
                } footer: {
                    Text("Optional — Loopa works fully without an account; everything stays local until you sign in. The token comes from the website's Settings page.")
                        .foregroundStyle(.secondary)
                }
            }
            if let message = appState.syncMessage ?? feedback {
                Section {
                    Text(message)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func openDashboard(_ account: AccountInfo) {
        if let url = URL(string: account.serverURL + "/dashboard") {
            NSWorkspace.shared.open(url)
        }
    }

    private func runSignIn() {
        busy = true
        feedback = nil
        let server = serverField
        let token = tokenField
        DispatchQueue.global(qos: .userInitiated).async {
            let result = appState.signInBlocking(server: server, token: token)
            DispatchQueue.main.async {
                busy = false
                feedback = result["message"] as? String
                if (result["ok"] as? Bool) == true { tokenField = "" }
            }
        }
    }

    private func runSync() {
        DispatchQueue.global(qos: .userInitiated).async {
            _ = appState.syncNowBlocking()
        }
    }
}

// MARK: - About

struct AboutSettingsView: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject private var spotify = SpotifyAuthManager.shared
    @StateObject private var updates = UpdateChecker()
    @State private var copied = false
    @State private var devClientID = SpotifyAuthManager.shared.developmentClientID

    var body: some View {
        Form {
            Section {
                LabeledContent("Version") {
                    Text(LoopaVersion.displayLine)
                        .foregroundStyle(.secondary)
                }
                LabeledContent("Build") {
                    Text(LoopaVersion.buildKindLabel)
                        .foregroundStyle(LoopaVersion.isSignedBuild ? Color.secondary : Color.signal)
                }
                if LoopaVersion.isBundled, !LoopaVersion.isSignedBuild {
                    Text("macOS warns once on first open of unsigned builds — that's Gatekeeper doing its job, not a malfunction.")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                HStack {
                    Button(updates.checking ? "Checking…" : "Check for Updates…") {
                        Task { await updates.check() }
                    }
                    .disabled(updates.checking)
                    if let url = updates.latestURL {
                        Button("Get it") { NSWorkspace.shared.open(url) }
                    }
                }
                if let result = updates.result {
                    Text(result)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            } footer: {
                Text("Checking contacts GitHub only when you click it. Loopa never uploads code, prompts, or file paths.")
                    .foregroundStyle(.secondary)
            }

            Section {
                Button(copied ? "Copied" : "Copy Diagnostics") {
                    LoopaDiagnostics.copy(appState: appState)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
                }
                if let account = appState.data.config.account {
                    HStack {
                        serverLink("Setup Guide", path: "/download", account: account)
                        serverLink("Privacy", path: "/privacy", account: account)
                    }
                }
            } footer: {
                Text("Diagnostics are safe by construction: versions, connection states, readiness categories — no paths, tokens, prompts, or hook contents.")
                    .foregroundStyle(.secondary)
            }

            developerSection
        }
    }

    /// Development-only: supply Loopa's Spotify Client ID at runtime. Hidden
    /// entirely once a production Client ID is baked into the bundle, so
    /// normal users never see it and can't replace the app identity.
    @ViewBuilder
    private var developerSection: some View {
        if !spotify.hasBundledClientID {
            Section {
                SecureField("Spotify Client ID", text: $devClientID)
                Button("Save") {
                    spotify.developmentClientID = devClientID.trimmingCharacters(in: .whitespacesAndNewlines)
                }
                .disabled(devClientID.trimmingCharacters(in: .whitespacesAndNewlines) == spotify.developmentClientID)
                if !spotify.developmentClientID.isEmpty {
                    Button("Clear", role: .destructive) {
                        devClientID = ""
                        spotify.developmentClientID = ""
                    }
                }
            } header: {
                Text("Developer")
            } footer: {
                Text("Development builds have no Spotify identity. Paste the Client ID of a Spotify app whose redirect URI is http://127.0.0.1:8888/callback. No client secret is used. Production builds bake this in and hide this section. See the README for setup.")
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func serverLink(_ label: String, path: String, account: AccountInfo) -> some View {
        Button(label) {
            if let url = URL(string: account.serverURL + path) {
                NSWorkspace.shared.open(url)
            }
        }
    }
}
