import AppKit
import SwiftUI

struct SoundRow: View {
    @EnvironmentObject var appState: AppState
    let state: AgentSoundState

    private var setting: SoundSetting {
        appState.data.config.sound(for: state)
    }

    private var issue: String? {
        appState.soundIssue(for: state)
    }

    var body: some View {
        HStack(spacing: 6) {
            // On/off is a first-class control, not a hidden context menu.
            Toggle("", isOn: Binding(
                get: { setting.enabled },
                set: { on in appState.updateSound(for: state) { $0.enabled = on } }
            ))
            .toggleStyle(.switch)
            .controlSize(.mini)
            .labelsHidden()
            .help(setting.enabled ? "Turn the \(state.label) sound off" : "Turn the \(state.label) sound on")
            Text(state.label)
                .font(.caption.weight(.medium))
                .foregroundStyle(setting.enabled ? .primary : .secondary)
                .frame(width: 48, alignment: .leading)
            if let issue {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption2)
                    .foregroundStyle(Color.signal)
                    .help(issue)
            }
            Text(summaryText)
                .font(.caption)
                .foregroundStyle(setting.enabled ? .secondary : .tertiary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(issue ?? "\(sourceDescription). \(state.supportNote)")
            Spacer()
            Button {
                appState.previewSound(state)
            } label: {
                Image(systemName: "play.circle")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Test the \(state.label) sound now — nothing is recorded")
            Button("Change…") {
                appState.openSoundPicker(for: state)
            }
            .buttonStyle(.plain)
            .font(.caption.weight(.medium))
            .foregroundStyle(Color.signal)
            .help("Choose the \(state.label) sound or music")
        }
        .contextMenu {
            Button("Reset to Loopa Ping") {
                appState.setSoundKind(.builtInPing, for: state)
            }
        }
    }

    /// With the toggle carrying on/off, the summary can keep saying what the
    /// sound *is* even while it's off.
    private var summaryText: String {
        var enabled = setting
        enabled.enabled = true
        return Soundboard.summary(for: enabled)
    }

    private var sourceDescription: String {
        switch setting.kind {
        case .builtInPing, .builtInAlarm: "Built-in sound"
        case .localFile: "Local file"
        case .localFolderPlaylist: "Folder playlist"
        case .spotify: "Spotify"
        case .appleMusicExperimental, .spotifyFuture: "Unavailable source"
        }
    }
}
