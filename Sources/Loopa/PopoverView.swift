import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct PopoverView: View {
    @EnvironmentObject var appState: AppState
    @State private var toolsExpanded = false
    @State private var accountExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            Divider()
            soundSection
            statsSection
            volumeRow
            controls
            if let error = appState.lastError {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            ToolsSection(expanded: $toolsExpanded)
            AccountSection(expanded: $accountExpanded)
            footer
        }
        .padding(14)
        .frame(width: 336)
        .onAppear {
            appState.refreshToolStatuses()
        }
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Loopa")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                Text("reverse Strava for engineers")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            StatePill(label: appState.stateLabel, tint: pillTint)
        }
    }

    // Neutral colors for ordinary states; green only means actively playing.
    private var pillTint: Color {
        appState.isPlaying ? .green : .secondary
    }

    // MARK: - Sound

    private var soundSection: some View {
        HStack(alignment: .top) {
            Image(systemName: appState.data.config.soundSource == .builtInPing ? "bell" : "music.note")
                .foregroundStyle(.secondary)
                .frame(width: 16)
            VStack(alignment: .leading, spacing: 1) {
                Text("Current sound")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Text(appState.currentSoundLabel)
                    .font(.callout.weight(.medium))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(appState.soundSubtitle)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
            soundMenu
        }
    }

    private var soundMenu: some View {
        Menu("Change sound") {
            Button {
                appState.selectSoundSource(.builtInPing)
            } label: {
                menuLabel("Loopa Ping (built-in)", checked: appState.data.config.soundSource == .builtInPing)
            }
            Button {
                chooseLocalFile()
            } label: {
                menuLabel("Custom local file…", checked: appState.data.config.soundSource == .localFile)
            }
            Divider()
            Button("Apple Music — coming soon") {}
                .disabled(true)
            Button("Spotify — future") {}
                .disabled(true)
        }
        .controlSize(.small)
        .fixedSize()
    }

    private func menuLabel(_ title: String, checked: Bool) -> some View {
        HStack {
            Text(title)
            if checked { Image(systemName: "checkmark") }
        }
    }

    private func chooseLocalFile() {
        let panel = NSOpenPanel()
        panel.title = "Choose your victory song"
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url {
            appState.selectSong(url: url)
        }
    }

    // MARK: - Stats

    private var statsSection: some View {
        VStack(spacing: 6) {
            statRow(icon: "checkmark.seal", label: "Tickets completed", value: "\(appState.data.session.ticketsCompleted)")
            statRow(icon: "arrow.triangle.2.circlepath", label: "Loops finished", value: "\(appState.data.session.loopsCompleted)")
            statRow(icon: "speaker.wave.3", label: "Victory noise", value: Format.duration(appState.displayedPlaySeconds))
            if let top = appState.topSource {
                HStack {
                    Text("Top tool")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    Spacer()
                    Text("\(top.source) · \(top.count)")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
        }
        .padding(10)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
    }

    private func statRow(icon: String, label: String, value: String) -> some View {
        HStack {
            Label(label, systemImage: icon)
                .font(.callout)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.callout.weight(.semibold))
                .monospacedDigit()
        }
    }

    // MARK: - Volume

    private var volumeRow: some View {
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
                .font(.caption)
                .monospacedDigit()
                .frame(width: 26, alignment: .trailing)
        }
    }

    // MARK: - Controls

    private var controls: some View {
        HStack {
            Button {
                if appState.isPlaying {
                    appState.stopPlayback(reason: "widget")
                } else {
                    appState.resumeFromWidget()
                }
            } label: {
                Label(playButtonTitle, systemImage: appState.isPlaying ? "stop.fill" : "play.fill")
                    .frame(maxWidth: .infinity)
            }
            .disabled(!appState.isPlaying && appState.resolveSoundURL() == nil)

            Button {
                appState.resetSession()
            } label: {
                Label("Reset session", systemImage: "arrow.counterclockwise")
            }
        }
    }

    private var playButtonTitle: String {
        if appState.isPlaying { return "Stop music" }
        return appState.data.session.savedResumePosition > 1 ? "Resume music" : "Start music"
    }

    // MARK: - Footer

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            Toggle("Desktop notifications", isOn: Binding(
                get: { appState.data.config.notificationsEnabled },
                set: { appState.setNotifications($0) }
            ))
            .toggleStyle(.switch)
            .controlSize(.mini)
            .font(.caption)

            HStack {
                Text("Session started \(Format.timeOfDay(appState.data.session.sessionStartedAt))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                Spacer()
                Button("Quit Loopa") {
                    NSApp.terminate(nil)
                }
                .buttonStyle(.plain)
                .font(.caption2)
                .foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - State pill

struct StatePill: View {
    let label: String
    let tint: Color

    var body: some View {
        Text(label)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 8)
            .padding(.vertical, 3)
            .background(tint.opacity(0.15), in: Capsule())
            .foregroundStyle(tint)
    }
}

// MARK: - Coding tools

struct ToolsSection: View {
    @EnvironmentObject var appState: AppState
    @Binding var expanded: Bool

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(Tool.allCases, id: \.rawValue) { tool in
                    ToolCard(tool: tool)
                }
            }
            .padding(.top, 6)
        } label: {
            HStack {
                Label("Coding tools", systemImage: "wrench.and.screwdriver")
                    .font(.callout.weight(.medium))
                Spacer()
                Text(connectedSummary)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
        .onChange(of: expanded) { isOpen in
            if isOpen { appState.refreshToolStatuses() }
        }
    }

    private var connectedSummary: String {
        let connected = appState.toolStatuses.values.filter { $0 == .connected }.count
        return connected > 0 ? "\(connected) connected" : ""
    }
}

struct ToolCard: View {
    @EnvironmentObject var appState: AppState
    let tool: Tool
    @State private var showDetails = false
    @State private var feedback: String?

    private var status: ToolStatus {
        appState.toolStatuses[tool] ?? .notConnected
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(nil) { showDetails.toggle() }
            } label: {
                HStack {
                    Image(systemName: showDetails ? "chevron.down" : "chevron.right")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                    Text(tool.displayName)
                        .font(.callout.weight(.medium))
                    Spacer()
                    StatePill(label: status.label, tint: statusTint)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if showDetails {
                Text(tool.blurb)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                HStack(spacing: 6) {
                    if tool.canAutoInstall {
                        Button(status == .stalePath ? "Update" : "Install") { runInstall() }
                            .disabled(status == .connected)
                        if status == .connected || status == .stalePath {
                            Button("Remove") { runUninstall() }
                        }
                    }
                    Button("Test") { runTest() }
                    Button("Copy snippet") { copySnippet() }
                }
                .controlSize(.small)

                ScrollView {
                    Text(tool.snippet)
                        .font(.system(size: 9.5, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(6)
                }
                .frame(height: 72)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))

                Text(tool.snippetInstructions)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)

                if let feedback {
                    Text(feedback)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(8)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
    }

    // Neutral pill colors: green only for a live, current connection; red only
    // for genuinely broken config.
    private var statusTint: Color {
        switch status {
        case .connected: return .green
        case .invalidConfig: return .red
        case .notConnected, .stalePath, .manualSetup, .experimental: return .secondary
        }
    }

    private func runInstall() {
        do {
            feedback = try tool.install()
        } catch {
            feedback = error.localizedDescription
        }
        appState.refreshToolStatuses()
    }

    private func runUninstall() {
        do {
            feedback = try tool.uninstall()
        } catch {
            feedback = error.localizedDescription
        }
        appState.refreshToolStatuses()
    }

    private func runTest() {
        let message = appState.handleTrigger(event: tool.eventName, source: tool.source)
        feedback = message
    }

    private func copySnippet() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(tool.snippet, forType: .string)
        feedback = "Copied. \(tool.snippetInstructions)"
    }
}

// MARK: - Account

struct AccountSection: View {
    @EnvironmentObject var appState: AppState
    @Binding var expanded: Bool
    @State private var serverField = "http://localhost:3000"
    @State private var tokenField = ""
    @State private var busy = false
    @State private var feedback: String?

    var body: some View {
        DisclosureGroup(isExpanded: $expanded) {
            VStack(alignment: .leading, spacing: 8) {
                if let account = appState.data.config.account {
                    signedInBody(account)
                } else {
                    signedOutBody
                }
                if let message = appState.syncMessage ?? feedback {
                    Text(message)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.top, 6)
        } label: {
            HStack {
                Label("Account", systemImage: "person.crop.circle")
                    .font(.callout.weight(.medium))
                Spacer()
                Text(summary)
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var summary: String {
        if appState.isSyncing { return "Syncing…" }
        if let account = appState.data.config.account { return "@\(account.username)" }
        return "Signed out"
    }

    private func signedInBody(_ account: AccountInfo) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Signed in as @\(account.username)")
                .font(.caption.weight(.medium))
            Text("\(appState.unsyncedEventCount) unsynced event(s) · syncs tickets, loops, and noise time — never code, prompts, or paths.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
            HStack {
                Button("Sync now") { runSync() }
                    .disabled(appState.isSyncing)
                Button("Sign out") { appState.signOut() }
            }
            .controlSize(.small)
        }
    }

    private var signedOutBody: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Optional. Everything works locally without an account — sign in only if you want profiles and leaderboards.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Server", text: $serverField)
                .textFieldStyle(.roundedBorder)
                .font(.caption)
            TextField("Token (from the website's /settings page)", text: $tokenField)
                .textFieldStyle(.roundedBorder)
                .font(.caption)
            Button(busy ? "Signing in…" : "Sign in") { runSignIn() }
                .controlSize(.small)
                .disabled(busy || tokenField.isEmpty)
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
