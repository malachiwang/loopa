import AppKit
import SwiftUI

struct PopoverView: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        // The catalog picker must win over onboarding: its "Change" buttons
        // appear inside the first-run flow too.
        if appState.showCatalogPicker {
            CatalogPickerView()
        } else if !appState.data.config.onboardingCompleted {
            OnboardingView()
        } else {
            MainWidgetView()
        }
    }
}

/// The main widget: a small music player wired to coding agents.
struct MainWidgetView: View {
    @EnvironmentObject var appState: AppState
    @State private var toolsExpanded = false
    @State private var accountExpanded = false
    @State private var aboutExpanded = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            PlayerSection()
            // One honest banner at a time, right under the player: an error
            // with its fix, or the single most useful setup step.
            if let error = appState.lastError {
                RecoveryBanner(message: error, action: appState.lastErrorAction)
            } else if let hint = setupHint {
                SetupHintBanner(hint: hint)
            }
            SoundboardSection()
            volumeRow
            Divider()
            ToolsSection(expanded: $toolsExpanded)
            statsSection
            AccountSection(expanded: $accountExpanded)
            AboutSection(expanded: $aboutExpanded)
            footer
        }
        .padding(14)
        .frame(width: 336)
        .onAppear { appState.refreshToolStatuses() }
    }

    /// The one thing most worth doing next, or nil when setup looks healthy.
    private var setupHint: SetupHint? {
        if !appState.toolStatuses.values.contains(.connected) {
            return SetupHint(message: "No agents connected — Loopa has nothing to react to yet.", actionLabel: "Connect") {
                toolsExpanded = true
            }
        }
        let config = appState.data.config
        if !config.doneSound.enabled, !config.pausedSound.enabled, !config.workingSound.enabled {
            return SetupHint(message: "All three sounds are off — events will count, but nothing will play.", actionLabel: "Choose") {
                appState.catalogTarget = .done
                appState.showCatalogPicker = true
            }
        }
        for state in AgentSoundState.allCases {
            if let issue = appState.soundIssue(for: state) {
                return SetupHint(message: "\(state.label): \(issue)", actionLabel: "Fix") {
                    appState.catalogTarget = state
                    appState.showCatalogPicker = true
                }
            }
        }
        return nil
    }

    // MARK: - Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 2) {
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
            if appState.agentStatus != .unknown {
                Text("Agent: \(appState.agentStatus.rawValue)\(appState.agentSource.map { " (\($0))" } ?? "")")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
        }
    }

    private var pillTint: Color {
        if appState.stateLabel == "Alarm" { return .red }
        return appState.isPlaying ? .green : .secondary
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

    // MARK: - Stats

    private var statsSection: some View {
        let today = appState.todayStats()
        return VStack(spacing: 5) {
            HStack {
                Text("Today")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if let goal = appState.data.session.goalTickets {
                    Text("Goal \(min(appState.data.session.ticketsCompleted, goal))/\(goal)\(appState.data.session.ticketsCompleted >= goal ? " ✓" : "")")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
            }
            statRow("Tickets", "\(today.tickets)")
            statRow("Permission idle", Format.duration(today.permissionIdle))
            statRow("Post-ticket idle", Format.duration(today.postTicketIdle))
            statRow("Loops (session)", "\(appState.data.session.loopsCompleted)")
            statRow("Victory noise (session)", Format.duration(appState.displayedPlaySeconds))
        }
        .padding(10)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
    }

    private func statRow(_ label: String, _ value: String) -> some View {
        HStack {
            Text(label)
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Text(value)
                .font(.caption.weight(.semibold))
                .monospacedDigit()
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
                Text("Session \(Format.timeOfDay(appState.data.session.sessionStartedAt))")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                goalMenu
                Button("Reset") { appState.resetSession() }
                    .buttonStyle(.plain)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Quit Loopa") { NSApp.terminate(nil) }
                    .buttonStyle(.plain)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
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
}

// MARK: - Player

/// The Now Playing module: cover art, track info, a scrubber that matters,
/// centered transport controls, and an unmissable Stop Music button.
struct PlayerSection: View {
    @EnvironmentObject var appState: AppState

    private var isPlaylist: Bool {
        appState.displaySetting.kind == .localFolderPlaylist
    }

    var body: some View {
        VStack(spacing: 10) {
            coverArt
            VStack(spacing: 2) {
                Text(appState.currentSoundTitle)
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(appState.currentSoundSubtitle)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                // Why is this playing? Agent event, manual play, or a test —
                // and while stopped, what will happen next.
                if let triggerLabel = appState.playbackTriggerLabel {
                    Text(triggerLabel)
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                } else if !appState.isPlaying {
                    Text(appState.data.config.doneSound.enabled
                         ? "Plays when an agent finishes"
                         : "Done sound is off")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
            }
            .frame(maxWidth: .infinity)
            scrubber
            transport
            stopButton
        }
        .padding(.vertical, 14)
        .padding(.horizontal, 12)
        .frame(maxWidth: .infinity)
        .background(
            LinearGradient(
                colors: [Color.accentColor.opacity(0.10), Color.primary.opacity(0.035)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            ),
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 0.5)
        )
    }

    private var coverArt: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 10)
                .fill(Color.primary.opacity(0.08))
            if let art = appState.currentArtwork {
                Image(nsImage: art)
                    .resizable()
                    .aspectRatio(contentMode: .fill)
                    .frame(width: 148, height: 148)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            } else {
                Image(systemName: placeholderSymbol)
                    .font(.system(size: 44, weight: .medium))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: 148, height: 148)
        .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
    }

    private var placeholderSymbol: String {
        switch appState.data.config.sound(for: appState.displayState).kind {
        case .builtInAlarm: "bell.badge"
        case .builtInPing: "bell.and.waves.left.and.right"
        default: "music.note"
        }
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
            .controlSize(.small)
            .disabled(appState.playbackDuration <= 0)
            Text(appState.playbackDuration > 0 ? Format.clock(appState.playbackDuration) : "–:––")
                .font(.caption2)
                .monospacedDigit()
                .foregroundStyle(.secondary)
                .frame(width: 34, alignment: .leading)
        }
    }

    /// shuffle · previous · play/pause · next · repeat, centered like a real player.
    private var transport: some View {
        HStack {
            Spacer()
            transportButton(
                symbol: "shuffle",
                active: isPlaylist && appState.displaySetting.playlistMode == .shuffle,
                enabled: isPlaylist,
                help: isPlaylist ? "Shuffle" : "Shuffle (folder playlists only)"
            ) {
                appState.toggleShuffle()
            }
            Spacer()
            transportButton(symbol: "backward.end.fill", active: false, enabled: isPlaylist, help: isPlaylist ? "Previous track" : "Previous (folder playlists only)") {
                appState.previousTrack()
            }
            Spacer()
            Button {
                appState.togglePlayPause()
            } label: {
                Image(systemName: appState.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(appState.isPlaying || appState.canPlay(.done) ? Color.primary : Color.secondary)
            }
            .buttonStyle(.plain)
            .disabled(!appState.isPlaying && !appState.canPlay(.done))
            .help(appState.isPlaying ? "Pause" : "Play")
            Spacer()
            transportButton(symbol: "forward.end.fill", active: false, enabled: isPlaylist, help: isPlaylist ? "Next track" : "Next (folder playlists only)") {
                appState.skip()
            }
            Spacer()
            transportButton(
                symbol: "repeat.1",
                active: !isPlaylist || appState.displaySetting.playlistMode == .repeatOne,
                enabled: isPlaylist,
                help: isPlaylist ? "Repeat one" : "Single sounds always loop"
            ) {
                appState.toggleRepeatOne()
            }
            Spacer()
        }
    }

    private func transportButton(symbol: String, active: Bool, enabled: Bool, help: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 14, weight: .semibold))
                .foregroundStyle(active ? Color.green : (enabled ? Color.primary : Color.secondary.opacity(0.5)))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .help(help)
    }

    private var stopButton: some View {
        Button {
            appState.stopPlayback(reason: "widget")
        } label: {
            Label("Stop Music", systemImage: "stop.fill")
                .frame(maxWidth: .infinity)
        }
        .disabled(!appState.isPlaying)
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

// MARK: - Banners

struct SetupHint {
    let message: String
    let actionLabel: String
    let action: () -> Void
}

/// An error with its fix attached. Dismissable; specific by construction.
struct RecoveryBanner: View {
    @EnvironmentObject var appState: AppState
    let message: String
    let action: RecoveryAction?

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.caption)
                .foregroundStyle(.orange)
            Text(message)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            if let action {
                Button(action.buttonLabel) { appState.perform(action) }
                    .controlSize(.mini)
            }
            Button {
                appState.clearError()
            } label: {
                Image(systemName: "xmark")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            .buttonStyle(.plain)
            .help("Dismiss")
        }
        .padding(8)
        .background(Color.orange.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
    }
}

/// The single most useful next setup step. Disappears when the state is fixed.
struct SetupHintBanner: View {
    let hint: SetupHint

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            Image(systemName: "sparkles")
                .font(.caption)
                .foregroundStyle(.secondary)
            Text(hint.message)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Button(hint.actionLabel, action: hint.action)
                .controlSize(.mini)
        }
        .padding(8)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 8))
    }
}
