import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The Agent Soundboard: one row per agent state (Done / Paused / Working),
/// each with its own sound, playlist mode, and test button.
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

    var body: some View {
        HStack(spacing: 6) {
            Text(state.label)
                .font(.caption.weight(.medium))
                .frame(width: 52, alignment: .leading)
            Text(Soundboard.summary(for: setting))
                .font(.caption)
                .foregroundStyle(setting.enabled ? .secondary : .tertiary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(state.supportNote)
            Spacer()
            Button {
                appState.previewSound(state)
            } label: {
                Image(systemName: "play.circle")
            }
            .buttonStyle(.plain)
            .foregroundStyle(.secondary)
            .help("Test the \(state.label) sound")
            Button("Change") {
                appState.catalogTarget = state
                appState.showCatalogPicker = true
            }
            .buttonStyle(.plain)
            .font(.caption.weight(.medium))
            .foregroundStyle(Color.accentColor)
            .help("Choose the \(state.label) sound or music")
        }
    }

    private var configMenu: some View {
        Menu {
            Button {
                appState.updateSound(for: state) { $0.enabled.toggle() }
            } label: {
                Text(setting.enabled ? "Turn off" : "Turn on")
            }
            Divider()
            soundChoice("Loopa Ping", kind: .builtInPing)
            soundChoice("Alarm Ping", kind: .builtInAlarm)
            Button("Local file…") { chooseFile() }
            Button("Folder playlist…") { chooseFolder() }
            if setting.kind == .localFolderPlaylist {
                Divider()
                ForEach([PlaylistMode.repeatOne, .sequential, .shuffle], id: \.rawValue) { mode in
                    Button {
                        appState.updateSound(for: state) { $0.playlistMode = mode }
                    } label: {
                        menuCheck(mode.label, checked: setting.playlistMode == mode)
                    }
                }
                Button {
                    appState.updateSound(for: state) { $0.newTrackPerEvent.toggle() }
                } label: {
                    menuCheck("New track per event", checked: setting.newTrackPerEvent)
                }
            }
        } label: {
            Image(systemName: "slider.horizontal.3")
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .help("Configure the \(state.label) sound. \(state.supportNote)")
    }

    private func soundChoice(_ title: String, kind: SoundSourceKind) -> some View {
        Button {
            appState.setSoundKind(kind, for: state)
        } label: {
            menuCheck(title, checked: setting.kind == kind)
        }
    }

    private func menuCheck(_ title: String, checked: Bool) -> some View {
        HStack {
            Text(title)
            if checked { Image(systemName: "checkmark") }
        }
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.title = "Choose the \(state.label) sound"
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        NSApp.activate(ignoringOtherApps: true)
        withPanelHeldOpen {
            if panel.runModal() == .OK, let url = panel.url {
                appState.setSoundFile(url, for: state)
            }
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose a folder for the \(state.label) sound"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        withPanelHeldOpen {
            if panel.runModal() == .OK, let url = panel.url {
                appState.setSoundFolder(url, for: state)
            }
        }
    }
}
