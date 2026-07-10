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
            musicSection
            statsSection
            volumeRow
            modeSection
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

    private var pillTint: Color {
        if appState.stateLabel == "Alarm" { return .red }
        return appState.isPlaying ? .green : .secondary
    }

    // MARK: - Music section (cover art + scrubber)

    private var musicSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 10) {
                coverArt
                VStack(alignment: .leading, spacing: 2) {
                    Text(appState.currentSoundLabel)
                        .font(.callout.weight(.semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Text(appState.soundSubtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                soundMenu
            }
            scrubber
            playlistControls
            controls
        }
    }

    private var coverArt: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 8)
                .fill(Color.primary.opacity(0.08))
            if let art = appState.currentArtwork {
                Image(nsImage: art)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 56, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
            } else {
                // Placeholder cover: the Loopa mark for the ping, a note for files.
                Image(systemName: appState.data.config.soundSource == .builtInPing ? "bell.and.waves.left.and.right" : "music.note")
                    .font(.system(size: 22, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 56, height: 56)
    }

    private var scrubber: some View {
        HStack(spacing: 8) {
            Text(Format.clock(appState.playbackPosition))
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 34, alignment: .trailing)
            Slider(
                value: Binding(
                    get: { min(appState.playbackPosition, max(0.1, appState.playbackDuration)) },
                    set: { appState.seek(to: $0) }
                ),
                in: 0...max(0.1, appState.playbackDuration)
            )
            .controlSize(.mini)
            .disabled(appState.playbackDuration <= 0)
            Text(appState.playbackDuration > 0 ? Format.clock(appState.playbackDuration) : "–:––")
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 34, alignment: .leading)
        }
    }

    private var soundMenu: some View {
        Menu {
            Button {
                appState.selectSoundSource(.builtInPing)
            } label: {
                menuLabel("Loopa Ping (built-in)", checked: appState.data.config.soundSource == .builtInPing)
            }
            Button {
                chooseLocalFile()
            } label: {
                menuLabel("Local file…", checked: appState.data.config.soundSource == .localFile)
            }
            Button {
                chooseFolder()
            } label: {
                menuLabel("Folder playlist…", checked: appState.data.config.soundSource == .localFolderPlaylist)
            }
            Divider()
            Button("Apple Music — coming soon") {}
                .disabled(true)
            Button("Spotify — future") {}
                .disabled(true)
        } label: {
            Image(systemName: "music.note.list")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Change sound")
    }

    private func menuLabel(_ title: String, checked: Bool) -> some View {
        HStack {
            Text(title)
            if checked { Image(systemName: "checkmark") }
        }
    }

    @ViewBuilder
    private var playlistControls: some View {
        if appState.data.config.soundSource == .localFolderPlaylist {
            HStack(spacing: 8) {
                Picker("", selection: Binding(
                    get: { appState.data.config.playlistMode },
                    set: { appState.setPlaylistMode($0) }
                )) {
                    Text("Repeat one").tag(PlaylistMode.repeatOne)
                    Text("In order").tag(PlaylistMode.sequential)
                    Text("Shuffle").tag(PlaylistMode.shuffle)
                }
                .pickerStyle(.segmented)
                .controlSize(.mini)
                .labelsHidden()

                Toggle("New track per ticket", isOn: Binding(
                    get: { appState.data.config.newTrackPerTicket },
                    set: { appState.setNewTrackPerTicket($0) }
                ))
                .toggleStyle(.checkbox)
                .controlSize(.mini)
                .font(.caption2)
            }
        }
    }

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

    private var goalMenu: some View {
        Menu {
            Button("No goal") { appState.setSessionGoal(nil) }
            ForEach([3, 5, 10, 25], id: \.self) { n in
                Button("\(n) tickets") { appState.setSessionGoal(n) }
            }
        } label: {
            Text(appState.data.session.goalTickets.map { "Goal: \($0)" } ?? "Set goal")
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Session ticket goal — a ritual, not a manager")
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

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose a folder of victory songs"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        if panel.runModal() == .OK, let url = panel.url {
            appState.selectFolder(url: url)
        }
    }

    // MARK: - Stats

    private var statsSection: some View {
        VStack(spacing: 6) {
            if let goal = appState.data.session.goalTickets {
                statRow(
                    icon: "target",
                    label: "Session goal",
                    value: "\(min(appState.data.session.ticketsCompleted, goal))/\(goal)\(appState.data.session.ticketsCompleted >= goal ? " ✓" : "")"
                )
            }
            statRow(icon: "checkmark.seal", label: "Tickets completed", value: "\(appState.data.session.ticketsCompleted)")
            statRow(icon: "arrow.triangle.2.circlepath", label: "Loops finished", value: "\(appState.data.session.loopsCompleted)")
            statRow(icon: "speaker.wave.3", label: "Victory noise", value: Format.duration(appState.displayedPlaySeconds))
            statRow(icon: "hand.raised", label: "Permission idle", value: Format.duration(appState.displayedPermissionIdle))
            statRow(icon: "zzz", label: "Post-ticket idle", value: Format.duration(appState.displayedPostTicketIdle))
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

    // MARK: - Playback mode

    private var modeSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            Picker("", selection: Binding(
                get: { appState.data.config.playbackMode },
                set: { appState.setPlaybackMode($0) }
            )) {
                ForEach(PlaybackMode.allCases, id: \.rawValue) { mode in
                    Text(mode.label).tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .controlSize(.small)
            .labelsHidden()

            Text(appState.data.config.playbackMode.supportNote)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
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
                goalMenu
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
        feedback = appState.handleEvent(type: .completion, event: tool.eventName, source: tool.source)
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
            Text("\(appState.unsyncedEventCount) unsynced event(s) · syncs tickets, loops, noise, and idle stats — never code, prompts, or paths.")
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
            Text("Optional. Everything works locally without an account — sign in only if you want the dashboard, friends, and leaderboards.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
            TextField("Server", text: $serverField)
                .textFieldStyle(.roundedBorder)
                .font(.caption)
            TextField("Token (from the website's Settings page)", text: $tokenField)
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
