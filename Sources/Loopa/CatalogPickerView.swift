import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// The music catalog picker. With Spotify's desktop app installed this is
/// real: paste a track link/URI, Loopa fetches its metadata (public oEmbed),
/// you confirm and assign it to Done / Paused / Working. Catalog *search*
/// still needs Web API credentials and stays honestly disabled. Presets
/// prefill the field — the user always confirms before anything is assigned.
struct CatalogPickerView: View {
    @EnvironmentObject var appState: AppState
    @State private var input = ""
    @State private var fetching = false
    @State private var fetched: ProviderItem?
    @State private var message: String?

    private var spotifyReady: Bool { SpotifyDesktop.isInstalled }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header

            sourceSection

            if spotifyReady {
                spotifyPasteSection
            }

            VStack(alignment: .leading, spacing: 8) {
                Text("Providers")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                providerRow(
                    name: "Spotify",
                    status: spotifyReady ? "Desktop ready" : "Unavailable",
                    detail: spotifyReady
                        ? "Controls the Spotify app directly. Paste a track link above — catalog search needs Web API credentials this build doesn't have."
                        : "Spotify app not installed on this Mac."
                )
                providerRow(
                    name: "Apple Music",
                    status: "Blocked",
                    detail: "MusicKit needs a signed app bundle with the MusicKit entitlement — not possible in this unsigned dev build."
                )
            }

            presetsSection
        }
        .padding(14)
        .frame(width: 336)
    }

    private var header: some View {
        HStack {
            Button {
                appState.showCatalogPicker = false
            } label: {
                Label("Back", systemImage: "chevron.left")
            }
            .buttonStyle(.plain)
            .font(.caption)
            .foregroundStyle(.secondary)
            Spacer()
            Text("Choose \(appState.catalogTarget.label) sound")
                .font(.callout.weight(.semibold))
            Spacer()
            Color.clear.frame(width: 40, height: 1)
        }
    }

    private var sourceSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Sounds on this Mac")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                sourceButton("Loopa Ping", symbol: "bell.and.waves.left.and.right") {
                    chooseBuiltIn(.builtInPing)
                }
                sourceButton("Alarm Ping", symbol: "bell.badge") {
                    chooseBuiltIn(.builtInAlarm)
                }
            }
            HStack(spacing: 6) {
                sourceButton("Local file…", symbol: "music.note") { chooseFile() }
                sourceButton("Local folder…", symbol: "folder") { chooseFolder() }
            }
        }
    }

    private func sourceButton(_ title: String, symbol: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .controlSize(.small)
    }

    private func chooseBuiltIn(_ kind: SoundSourceKind) {
        appState.setSoundKind(kind, for: appState.catalogTarget)
        appState.showCatalogPicker = false
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.title = "Choose the \(appState.catalogTarget.label) sound"
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        NSApp.activate(ignoringOtherApps: true)
        withPanelHeldOpen {
            if panel.runModal() == .OK, let url = panel.url {
                appState.setSoundFile(url, for: appState.catalogTarget)
                appState.showCatalogPicker = false
            }
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose a folder for the \(appState.catalogTarget.label) sound"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        withPanelHeldOpen {
            if panel.runModal() == .OK, let url = panel.url {
                appState.setSoundFolder(url, for: appState.catalogTarget)
                appState.showCatalogPicker = false
            }
        }
    }

    // MARK: - Spotify paste flow

    private var spotifyPasteSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Add a Spotify track")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                TextField("Paste a Spotify track link or URI…", text: $input)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption)
                    .onSubmit { fetch() }
                Button(fetching ? "…" : "Fetch") { fetch() }
                    .controlSize(.small)
                    .disabled(fetching || SpotifyDesktop.parseTrackURI(input) == nil)
            }
            if SpotifyDesktop.parseTrackURI(input) == nil, !input.isEmpty {
                Text("That doesn't look like a Spotify track link (open.spotify.com/track/… or spotify:track:…).")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if let fetched {
                fetchedTrackCard(fetched)
            }
            if let message {
                Text(message)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(8)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
    }

    private func fetchedTrackCard(_ item: ProviderItem) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 8) {
                AsyncImage(url: item.artworkURL.flatMap(URL.init(string:))) { image in
                    image.resizable().aspectRatio(contentMode: .fill)
                } placeholder: {
                    RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08))
                }
                .frame(width: 36, height: 36)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title)
                        .font(.caption.weight(.medium))
                        .lineLimit(1)
                    Text("Spotify track")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Spacer()
            }
            HStack(spacing: 6) {
                Text("Use for \(appState.catalogTarget.label)?")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                Button("Confirm") {
                    appState.assignProviderTrack(item, to: appState.catalogTarget)
                    appState.showCatalogPicker = false
                }
                .controlSize(.small)
            }
        }
        .padding(6)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 6))
    }

    private func fetch() {
        guard let uri = SpotifyDesktop.parseTrackURI(input) else { return }
        fetching = true
        message = nil
        Task { @MainActor in
            let item = await SpotifyDesktop.fetchMetadata(uri: uri)
            fetching = false
            if let item {
                fetched = item
            } else {
                message = "Couldn't fetch that track's info. Check the link, or your network."
            }
        }
    }

    // MARK: - Providers & presets

    private func providerRow(name: String, status: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack {
                Text(name)
                    .font(.caption.weight(.medium))
                Spacer()
                StatePill(label: status, tint: status == "Desktop ready" ? .green : .secondary)
            }
            Text(detail)
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(8)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
    }

    /// Known canonical track URIs for the joke presets. Nothing is bundled or
    /// auto-assigned: the preset just fills the paste field and fetches, and
    /// the user confirms what they see before assigning.
    private static let presetURIs: [String: String] = [
        "Rickroll preset": "spotify:track:4cOdK2wGLETKBW3PvgPWqT",
        "We Are Number One preset": "spotify:track:6oGkY8mIYw4stpv4E8wJGF",
    ]

    private var presetsSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Presets")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            ForEach(MusicProviders.presets, id: \.label) { preset in
                HStack {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(preset.label)
                            .font(.caption.weight(.medium))
                        Text("suggested for the \(preset.state.label) sound")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                    Spacer()
                    if spotifyReady, let uri = Self.presetURIs[preset.label] {
                        Button("Load") {
                            input = uri
                            fetch()
                        }
                        .controlSize(.small)
                    } else {
                        Text("Connect Spotify or Apple Music")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(8)
                .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
            }
            Text("Presets load the track for your confirmation — Loopa never bundles or auto-assigns copyrighted audio.")
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
