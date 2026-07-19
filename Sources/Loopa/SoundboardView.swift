import AppKit
import SwiftUI

/// The Agent Soundboard: one row per agent state (Done / Paused / Working),
/// each showing what's assigned, where it comes from, whether it's currently
/// usable, and how to test or change it.
struct SoundboardSection: View {
    @EnvironmentObject var appState: AppState

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Agent Soundboard")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(AgentSoundState.allCases, id: \.rawValue) { state in
                SoundRow(state: state)
            }
        }
    }
}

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
            Text(state.label)
                .font(.caption.weight(.medium))
                .frame(width: 52, alignment: .leading)
            if let issue {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.caption2)
                    .foregroundStyle(.orange)
                    .help(issue)
            }
            Text(Soundboard.summary(for: setting))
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
            .help("Test the \(state.label) sound now")
            Button("Change") {
                appState.catalogTarget = state
                appState.showCatalogPicker = true
            }
            .buttonStyle(.plain)
            .font(.caption.weight(.medium))
            .foregroundStyle(Color.accentColor)
            .help("Choose the \(state.label) sound or music")
        }
        .contextMenu {
            Button(setting.enabled ? "Turn off" : "Turn on") {
                appState.updateSound(for: state) { $0.enabled.toggle() }
            }
            Button("Reset to Loopa Ping") {
                appState.setSoundKind(.builtInPing, for: state)
            }
        }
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
