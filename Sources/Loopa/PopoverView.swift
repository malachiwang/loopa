import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct PopoverView: View {
    @EnvironmentObject var appState: AppState
    @State private var hookExpanded = false
    @State private var hookFeedback: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            Divider()
            soundRow
            statsBlock
            volumeRow
            controls
            if let error = appState.lastError {
                Text(error)
                    .font(.caption2)
                    .foregroundStyle(.red)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Divider()
            hookSection
            footer
        }
        .padding(14)
        .frame(width: 320)
    }

    // MARK: - Header

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Loopa")
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                Text("The reverse Strava for engineers")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Text(appState.stateLabel)
                .font(.caption.weight(.semibold))
                .padding(.horizontal, 8)
                .padding(.vertical, 3)
                .background(badgeColor.opacity(0.18), in: Capsule())
                .foregroundStyle(badgeColor)
        }
    }

    private var badgeColor: Color {
        if appState.isPlaying { return .green }
        return appState.data.config.selectedSongPath == nil ? .orange : .secondary
    }

    // MARK: - Sound

    private var soundRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Image(systemName: "music.note")
                    .foregroundStyle(.secondary)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Current sound")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                    Text(appState.songLabel)
                        .font(.callout.weight(.medium))
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(appState.data.config.selectedSongPath == nil ? Color.orange : Color.primary)
                }
                Spacer()
                Button(appState.data.config.selectedSongPath == nil ? "Choose…" : "Change…") {
                    chooseSound()
                }
                .controlSize(.small)
            }
            if appState.data.config.selectedSongPath == nil {
                Text("Pick a local audio file to be your victory song.")
                    .font(.caption2)
                    .foregroundStyle(.orange)
            }
        }
    }

    // MARK: - Stats

    private var statsBlock: some View {
        VStack(spacing: 6) {
            statRow(icon: "checkmark.seal", label: "Tickets completed", value: "\(appState.data.session.ticketsCompleted)")
            statRow(icon: "arrow.triangle.2.circlepath", label: "Loops finished", value: "\(appState.data.session.loopsCompleted)")
            statRow(icon: "speaker.wave.3", label: "Victory noise", value: Format.duration(appState.displayedPlaySeconds))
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
            .disabled(!appState.isPlaying && appState.data.config.selectedSongPath == nil)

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

    // MARK: - Claude hook

    private var hookSection: some View {
        DisclosureGroup(isExpanded: $hookExpanded) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Make Claude Code celebrate with you: add this to ~/.claude/settings.json. The Stop event (recommended) fires when Claude finishes a run.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)

                ScrollView {
                    Text(HookInstaller.snippet)
                        .font(.system(size: 10, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(6)
                }
                .frame(height: 110)
                .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))

                HStack {
                    Button("Copy snippet") {
                        NSPasteboard.general.clearContents()
                        NSPasteboard.general.setString(HookInstaller.snippet, forType: .string)
                        hookFeedback = "Copied to clipboard."
                    }
                    Button("Install hook") {
                        do {
                            hookFeedback = try HookInstaller.installHook()
                        } catch {
                            hookFeedback = "Install failed: \(error.localizedDescription)"
                        }
                    }
                }
                .controlSize(.small)

                if let hookFeedback {
                    Text(hookFeedback)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                Text("Verify with /hooks inside Claude Code. Test from a terminal:\nloopa trigger --event Stop")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 6)
        } label: {
            Label("Claude hook", systemImage: "link")
                .font(.callout.weight(.medium))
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

    // MARK: - Actions

    private func chooseSound() {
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
}
