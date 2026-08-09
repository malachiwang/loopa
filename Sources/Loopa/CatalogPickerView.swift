import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Keeps file-picker call sites explicit: the modal panel runs inside this
/// scope while the presenting surface stays put.
@discardableResult
func withPanelHeldOpen<T>(_ work: () -> T) -> T {
    work()
}

/// The music catalog picker. With Spotify's desktop app installed this is
/// real: paste a track link/URI, Loopa fetches its metadata (public oEmbed),
/// you confirm and assign it to Done / Paused / Working. Catalog *search*
/// still needs Web API credentials and stays honestly disabled. Presets
/// prefill the field — the user always confirms before anything is assigned.
struct CatalogPickerView: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject private var spotify = SpotifyAuthManager.shared
    @State private var input = ""
    @State private var fetching = false
    @State private var fetched: ProviderItem?
    @State private var message: String?
    @State private var searchQuery = ""
    @State private var searchResults: [ProviderItem] = []
    @State private var clientID = SpotifyAuthManager.shared.developmentClientID
    @State private var deviceMessage: String?
    /// nil = still probing. Authorization alone is not "ready" — this is the
    /// real answer to "would a Done event actually make sound right now?"
    @State private var playbackReady: Bool?

    private var desktopInstalled: Bool { SpotifyDesktop.isInstalled }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                header

                sourceSection
                spotifyConnectionSection

                spotifyPasteSection

                providerRow(
                    name: "Apple Music", status: "Blocked",
                    detail: "MusicKit needs a signed app bundle with the MusicKit entitlement — not possible in this unsigned dev build."
                )

                presetsSection
            }
            .padding(14)
        }
        .frame(width: 336)
        .frame(maxHeight: 680)
        .task {
            if spotify.connected {
                try? await spotify.refreshProfile()
                await probePlayback()
            }
        }
        .onChange(of: spotify.connected) { connected in
            if connected {
                Task {
                    try? await spotify.refreshProfile()
                    await probePlayback()
                }
            } else {
                playbackReady = nil
            }
        }
    }

    private func probePlayback() async {
        deviceMessage = nil
        do {
            playbackReady = try await SpotifyWebAPI.shared.hasAvailableDevice()
        } catch {
            playbackReady = false
            deviceMessage = error.localizedDescription
        }
    }

    private var spotifyConnectionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Spotify")
                    .font(.caption.weight(.semibold))
                Spacer()
                spotifyStatusPill
            }
            if spotify.connected {
                Text([spotify.accountName, spotify.product?.capitalized].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                if spotify.product?.lowercased() != "premium" {
                    Text(desktopInstalled
                         ? "Web playback needs Spotify Premium, so Loopa will control the Spotify app on this Mac instead (and say so in Now Playing)."
                         : "Web playback needs Spotify Premium, and the Spotify app isn't installed — assignments will fall back to Loopa Ping.")
                        .font(.caption2)
                        .foregroundStyle(Color.signal)
                        .fixedSize(horizontal: false, vertical: true)
                }
                readinessLine
                HStack {
                    if playbackReady == false, desktopInstalled {
                        Button("Open Spotify") { openSpotifyApp() }
                    }
                    Button("Check again") { Task { await probePlayback() } }
                    Button("Reconnect") { Task { await spotify.connect() } }
                    Button("Disconnect", role: .destructive) { spotify.disconnect() }
                }
                .controlSize(.small)
                if let deviceMessage {
                    Text(deviceMessage).font(.caption2).foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                HStack(spacing: 6) {
                    TextField("Search Spotify tracks…", text: $searchQuery)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
                        .onSubmit { search() }
                    Button(fetching ? "…" : "Search") { search() }
                        .disabled(fetching || searchQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
                ForEach(searchResults, id: \.itemId) { item in
                    Button { fetched = item; message = nil } label: {
                        searchResult(item)
                    }
                    .buttonStyle(.plain)
                }
            } else {
                Text("Connect Spotify to search the catalog and assign real tracks. No password ever touches Loopa — authorization happens in your browser.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(spotify.connecting ? "Connecting…" : "Connect Spotify") {
                    Task { await spotify.connect() }
                }
                .disabled(spotify.connecting || spotify.clientID == nil)
                .controlSize(.small)
                if !spotify.hasBundledClientID {
                    Text("Development build: paste the public Spotify Client ID. In Spotify Dashboard, register http://127.0.0.1/callback as the redirect URI (Spotify permits a dynamic loopback port). No client secret is used. You can replace an incorrect ID here.")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                    SecureField("Development Client ID", text: $clientID)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
                    Button("Save Client ID") {
                        spotify.developmentClientID = clientID.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                    .disabled(clientID.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .controlSize(.small)
                }
                if desktopInstalled {
                    Text("Without connecting, you can still paste a track link below — Loopa will control the Spotify app on this Mac.")
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            if let status = spotify.statusMessage {
                Text(status).font(.caption2).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(8)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
    }

    /// One pill, three honest words: what Spotify can do right now.
    private var spotifyStatusPill: some View {
        if spotify.connecting {
            StatePill(label: "Connecting…", tint: .secondary)
        } else if !spotify.connected {
            StatePill(label: desktopInstalled ? "App only" : "Not connected", tint: .secondary)
        } else if playbackReady == true {
            StatePill(label: "Ready", tint: .green)
        } else if playbackReady == false {
            StatePill(label: desktopInstalled ? "Authorized · app fallback" : "No device", tint: .signal)
        } else {
            StatePill(label: "Authorized", tint: .secondary)
        }
    }

    /// Authorization is not readiness; this line answers the second half.
    @ViewBuilder
    private var readinessLine: some View {
        switch playbackReady {
        case .some(true):
            Text("Playback ready — a Spotify device is available.")
                .font(.caption2)
                .foregroundStyle(.secondary)
        case .some(false):
            Text(desktopInstalled
                 ? "No Spotify device is active yet. Events would fall back to the Spotify app on this Mac. Open Spotify and play any track once for Web playback."
                 : "No Spotify device is available. Open Spotify somewhere and play any track once, then check again.")
                .font(.caption2)
                .foregroundStyle(Color.signal)
                .fixedSize(horizontal: false, vertical: true)
        case .none:
            Text("Checking playback readiness…")
                .font(.caption2)
                .foregroundStyle(.tertiary)
        }
    }

    private func openSpotifyApp() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.spotify.client") {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }

    private func searchResult(_ item: ProviderItem) -> some View {
        HStack(spacing: 8) {
            AsyncImage(url: item.artworkURL.flatMap(URL.init(string:))) { image in image.resizable().aspectRatio(contentMode: .fill) }
            placeholder: { RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.08)) }
            .frame(width: 34, height: 34).clipShape(RoundedRectangle(cornerRadius: 4))
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.caption.weight(.medium)).lineLimit(1)
                Text([item.artist, item.album].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            if item.isExplicit == true { Text("E").font(.caption2.bold()).foregroundStyle(.secondary) }
            if let ms = item.durationMs { Text(Format.clock(Double(ms) / 1000)).font(.caption2).monospacedDigit().foregroundStyle(.tertiary) }
        }
        .contentShape(Rectangle())
    }

    /// Sheet chrome: title left, Done right — the standard way a settings
    /// sheet closes (Escape works too, via the sheet itself).
    private var header: some View {
        HStack {
            Text("Choose \(appState.catalogTarget.label) sound")
                .font(.callout.weight(.semibold))
            Spacer()
            Button("Done") {
                appState.showCatalogPicker = false
            }
            .keyboardShortcut(.defaultAction)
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
                    Text([item.artist, item.album, "Spotify"].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption2)
                        .foregroundStyle(.tertiary)
                }
                Spacer()
            }
            HStack(spacing: 6) {
                Text("Assign to:")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                ForEach(AgentSoundState.allCases, id: \.rawValue) { state in
                    Button(state.label) {
                        appState.assignProviderTrack(item, to: state)
                        message = "\(item.title) is now the \(state.label) sound."
                    }
                    .controlSize(.small)
                }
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
            let id = uri.components(separatedBy: ":").last ?? ""
            let item = spotify.connected ? (try? await SpotifyWebAPI.shared.track(id: id)) : await SpotifyDesktop.fetchMetadata(uri: uri)
            fetching = false
            if let item {
                fetched = item
            } else {
                message = "Couldn't fetch that track's info. Check the link, or your network."
            }
        }
    }

    private func search() {
        guard spotify.connected else { return }
        fetching = true
        message = nil
        Task { @MainActor in
            do {
                searchResults = try await SpotifyWebAPI.shared.search(searchQuery)
                if searchResults.isEmpty { message = "No Spotify tracks found." }
            } catch {
                message = error.localizedDescription
            }
            fetching = false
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
                    if spotify.connected {
                        Button("Search") {
                            searchQuery = preset.query
                            search()
                        }
                        .controlSize(.small)
                    } else {
                        Text("Connect Spotify")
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
