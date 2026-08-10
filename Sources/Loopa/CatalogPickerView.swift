import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Keeps file-picker call sites explicit: the modal panel runs inside this
/// scope while the presenting surface stays put.
@discardableResult
func withPanelHeldOpen<T>(_ work: () -> T) -> T {
    work()
}

/// The sound picker. It always chooses a sound *for the state that opened it*
/// (`appState.catalogTarget`): pick a built-in sound, a local file/folder, or
/// a Spotify track, and it's assigned to that state and the sheet closes —
/// no second "assign to…" step, no scrolling to a hidden control.
struct CatalogPickerView: View {
    @EnvironmentObject var appState: AppState
    @ObservedObject private var spotify = SpotifyAuthManager.shared
    @State private var input = ""
    @State private var fetching = false
    @State private var fetched: ProviderItem?
    @State private var message: String?
    @State private var searchQuery = ""
    @State private var searchResults: [ProviderItem] = []
    @State private var selected: ProviderItem?
    @State private var searching = false
    @State private var searchGeneration = 0
    @State private var searchTask: Task<Void, Never>?
    @State private var deviceMessage: String?
    @State private var advancedExpanded = false
    /// nil = still probing. Authorization alone is not "ready" — this is the
    /// real answer to "would a Done event actually make sound right now?"
    @State private var playbackReady: Bool?

    private var desktopInstalled: Bool { SpotifyDesktop.isInstalled }
    private var target: AgentSoundState { appState.catalogTarget }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                header
                sourceSection
                spotifyConnectionSection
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

    // MARK: - Header

    private var header: some View {
        HStack {
            Text("Choose \(target.label) sound")
                .font(.callout.weight(.semibold))
            Spacer()
            Button("Done") { appState.showCatalogPicker = false }
                .keyboardShortcut(.cancelAction)
        }
    }

    // MARK: - Local sources

    private var sourceSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Sounds on this Mac")
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            HStack(spacing: 6) {
                sourceButton("Loopa Ping", symbol: "bell.and.waves.left.and.right") { chooseBuiltIn(.builtInPing) }
                sourceButton("Alarm Ping", symbol: "bell.badge") { chooseBuiltIn(.builtInAlarm) }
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
        appState.setSoundKind(kind, for: target)
        appState.showCatalogPicker = false
    }

    private func chooseFile() {
        let panel = NSOpenPanel()
        panel.title = "Choose the \(target.label) sound"
        panel.allowedContentTypes = [.audio]
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        NSApp.activate(ignoringOtherApps: true)
        withPanelHeldOpen {
            if panel.runModal() == .OK, let url = panel.url {
                appState.setSoundFile(url, for: target)
                appState.showCatalogPicker = false
            }
        }
    }

    private func chooseFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose a folder for the \(target.label) sound"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        NSApp.activate(ignoringOtherApps: true)
        withPanelHeldOpen {
            if panel.runModal() == .OK, let url = panel.url {
                appState.setSoundFolder(url, for: target)
                appState.showCatalogPicker = false
            }
        }
    }

    // MARK: - Spotify

    private var spotifyConnectionSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Spotify").font(.caption.weight(.semibold))
                Spacer()
                spotifyStatusPill
            }

            if spotify.connected {
                connectedBody
            } else if spotify.connecting {
                Text("Waiting for Spotify authorization in your browser…")
                    .font(.caption2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            } else if spotify.needsReconnect {
                Text("Spotify needs to be reconnected.")
                    .font(.caption2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Reconnect Spotify") { Task { await spotify.connect() } }
                    .controlSize(.small)
            } else if spotify.isConfigured {
                Text("Connect Spotify to search for tracks and use them as Loopa sounds.")
                    .font(.caption2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Connect Spotify") { Task { await spotify.connect() } }
                    .controlSize(.small)
            } else {
                Text("Spotify connection isn't available in this development build.")
                    .font(.caption2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Configure in About → Developer") {
                    appState.showCatalogPicker = false
                    appState.openSettings?(.about)
                }
                .controlSize(.small)
            }

            if let status = spotify.statusMessage, !spotify.connected {
                Text(status).font(.caption2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            advancedLinkSection
            if let fetched {
                fetchedTrackCard(fetched)
            }
        }
        .padding(8)
        .background(Color.primary.opacity(0.04), in: RoundedRectangle(cornerRadius: 8))
    }

    /// Connected: readiness, live search, and a demoted Disconnect.
    private var connectedBody: some View {
        VStack(alignment: .leading, spacing: 8) {
            if playbackReady == false {
                readinessLine
                HStack {
                    if desktopInstalled { Button("Open Spotify") { openSpotifyApp() } }
                    Button("Check again") { Task { await probePlayback() } }
                }
                .controlSize(.small)
            }
            if let deviceMessage {
                Text(deviceMessage).font(.caption2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            // Live search — results populate as you type.
            TextField("Search Spotify tracks…", text: $searchQuery)
                .textFieldStyle(.roundedBorder)
                .font(.caption)
                .onChange(of: searchQuery) { _ in scheduleSearch() }
                .onSubmit { runSearchNow() }

            if searching {
                HStack(spacing: 6) {
                    ProgressView().controlSize(.small)
                    Text("Searching…").font(.caption2).foregroundStyle(.tertiary)
                }
            } else if searchResults.isEmpty, searchQuery.isEmpty {
                suggestionChips
            }

            // Confirm sits right under the search field — never at the bottom
            // of the scroll. The highlighted row shows which track this is.
            if let selected {
                Button { assign(selected) } label: {
                    Label("Use for \(target.label)", systemImage: "checkmark.circle.fill")
                        .frame(maxWidth: .infinity)
                }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
                .tint(.signal)
            }

            ForEach(searchResults, id: \.itemId) { item in
                resultRow(item)
            }
            if let message {
                Text(message).font(.caption2).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Divider().padding(.vertical, 2)
            Button("Disconnect", role: .destructive) { spotify.disconnect() }
                .controlSize(.small)
        }
    }

    /// A selectable result: single click highlights, double click assigns to
    /// the target and closes. The confirm button above assigns the highlight.
    private func resultRow(_ item: ProviderItem) -> some View {
        let isSelected = selected?.itemId == item.itemId
        return Button {
            selected = item
        } label: {
            HStack(spacing: 8) {
                AsyncImage(url: item.artworkURL.flatMap(URL.init(string:))) { image in
                    image.resizable().aspectRatio(contentMode: .fill)
                } placeholder: {
                    RoundedRectangle(cornerRadius: 4).fill(Color.primary.opacity(0.08))
                }
                .frame(width: 36, height: 36).clipShape(RoundedRectangle(cornerRadius: 4))
                VStack(alignment: .leading, spacing: 1) {
                    Text(item.title).font(.caption.weight(.medium)).lineLimit(1)
                    Text([item.artist, item.album].compactMap { $0 }.joined(separator: " · "))
                        .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                if item.isExplicit == true {
                    Text("E").font(.caption2.bold()).foregroundStyle(.secondary)
                }
                if let ms = item.durationMs {
                    Text(Format.clock(Double(ms) / 1000)).font(.caption2).monospacedDigit().foregroundStyle(.tertiary)
                }
            }
            .padding(6)
            .background(isSelected ? Color.accentColor.opacity(0.20) : Color.clear,
                        in: RoundedRectangle(cornerRadius: 6))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture(count: 2).onEnded { assign(item) })
        .help("Click to select · double-click to use for \(target.label)")
    }

    private var suggestionChips: some View {
        HStack(spacing: 8) {
            Text("Try").font(.caption2).foregroundStyle(.tertiary)
            ForEach(MusicProviders.presets, id: \.label) { preset in
                Button(preset.query) { searchQuery = preset.query }
                    .buttonStyle(.link)
                    .font(.caption2)
            }
        }
    }

    private func assign(_ item: ProviderItem) {
        appState.assignProviderTrack(item, to: target)
        appState.showCatalogPicker = false
    }

    // MARK: - Live search (debounced, stale-safe)

    private func scheduleSearch() {
        searchTask?.cancel()
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        selected = nil
        guard query.count >= 2 else {
            searchResults = []
            searching = false
            message = nil
            return
        }
        searchGeneration += 1
        let generation = searchGeneration
        searchTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 280_000_000) // debounce
            guard !Task.isCancelled, generation == searchGeneration else { return }
            await performSearch(query, generation: generation)
        }
    }

    /// Enter searches immediately, skipping the debounce.
    private func runSearchNow() {
        searchTask?.cancel()
        let query = searchQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return }
        searchGeneration += 1
        let generation = searchGeneration
        Task { @MainActor in await performSearch(query, generation: generation) }
    }

    private func performSearch(_ query: String, generation: Int) async {
        guard spotify.connected else { return }
        searching = true
        do {
            let results = try await SpotifyWebAPI.shared.search(query)
            // A newer keystroke may have superseded this request — its stale
            // results must never overwrite the newer query's.
            guard generation == searchGeneration else { return }
            searchResults = results
            selected = nil
            message = results.isEmpty ? "No tracks found." : nil
        } catch {
            guard generation == searchGeneration else { return }
            message = error.localizedDescription
        }
        if generation == searchGeneration { searching = false }
    }

    // MARK: - Readiness

    private func probePlayback() async {
        deviceMessage = nil
        do {
            playbackReady = try await SpotifyWebAPI.shared.hasAvailableDevice()
        } catch {
            playbackReady = false
            deviceMessage = error.localizedDescription
        }
    }

    private var spotifyStatusPill: some View {
        if spotify.connecting {
            StatePill(label: "Connecting…", tint: .secondary)
        } else if spotify.connected {
            if playbackReady == true {
                StatePill(label: "Ready", tint: .green)
            } else if playbackReady == false {
                StatePill(label: desktopInstalled ? "App fallback" : "No device", tint: .signal)
            } else {
                StatePill(label: "Connected", tint: .secondary)
            }
        } else if spotify.needsReconnect {
            StatePill(label: "Reconnect", tint: .signal)
        } else if spotify.isConfigured {
            StatePill(label: "Not connected", tint: .secondary)
        } else {
            StatePill(label: "Unavailable", tint: .secondary)
        }
    }

    @ViewBuilder
    private var readinessLine: some View {
        Text(desktopInstalled
             ? "No Spotify device is active yet. Events would use the Spotify app on this Mac. Open Spotify and play any track once for Web playback."
             : "No Spotify device is available. Open Spotify somewhere and play any track once, then check again.")
            .font(.caption2)
            .foregroundStyle(Color.signal)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func openSpotifyApp() {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.spotify.client") {
            NSWorkspace.shared.openApplication(at: url, configuration: .init())
        }
    }

    // MARK: - Advanced: assign from a Spotify link (demoted secondary path)

    private var advancedLinkSection: some View {
        DisclosureGroup(isExpanded: $advancedExpanded) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    TextField("Paste a Spotify track link…", text: $input)
                        .textFieldStyle(.roundedBorder)
                        .font(.caption)
                        .onSubmit { fetch() }
                    Button(fetching ? "…" : "Add") { fetch() }
                        .controlSize(.small)
                        .disabled(fetching || SpotifyDesktop.parseTrackURI(input) == nil)
                }
                if SpotifyDesktop.parseTrackURI(input) == nil, !input.isEmpty {
                    Text("That doesn't look like a Spotify track link.")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            .padding(.top, 4)
        } label: {
            Text("Assign from a Spotify link")
                .font(.caption2).foregroundStyle(.secondary)
        }
    }

    /// A pasted link resolves to one track — assigned to the picker's target,
    /// same as a search result.
    private func fetchedTrackCard(_ item: ProviderItem) -> some View {
        HStack(spacing: 8) {
            AsyncImage(url: item.artworkURL.flatMap(URL.init(string:))) { image in
                image.resizable().aspectRatio(contentMode: .fill)
            } placeholder: {
                RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.08))
            }
            .frame(width: 36, height: 36).clipShape(RoundedRectangle(cornerRadius: 6))
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.caption.weight(.medium)).lineLimit(1)
                Text([item.artist, item.album].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
            }
            Spacer()
            Button("Use for \(target.label)") { assign(item) }
                .controlSize(.small)
                .buttonStyle(.borderedProminent)
                .tint(.signal)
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
}
