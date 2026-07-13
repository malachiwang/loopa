import AppKit
import Foundation

// MARK: - Provider abstraction
//
// Provider-neutral music layer. Local playback and Spotify are implemented;
// Apple Music remains an honest blocked state rather than a fake Connect.
//
// v0.6 capability spike findings (also in the README):
//
//   Spotify — two viable paths, neither shippable unconfigured:
//     1. AppleScript control of the Spotify desktop app: play/pause/seek/
//        volume/`play track "spotify:track:…"` all work with no OAuth, but
//        catalog SEARCH does not exist over AppleScript, and Loopa's loop
//        counting/interruption model can't observe track-finished events
//        reliably. Feasible as a "play a chosen URI" provider once a catalog
//        source exists.
//     2. Web API + OAuth (search) plus Connect/Web-Playback (playback):
//        needs registered client credentials and Premium for playback.
//   Verdict: architecture + picker shell shipped; playback not claimed.
//
//   Apple Music — MusicKit requires a signed app bundle with the MusicKit
//   entitlement provisioned through an Apple Developer account. A `swift
//   build` binary cannot honestly do this. Verdict: blocked on signing;
//   surfaced as unavailable with the reason.

enum ProviderAvailability {
    case ready
    case notConfigured(String) // present on this machine / plausible, but needs credentials or setup
    case unavailable(String)   // cannot work in this build; reason shown verbatim

    var label: String {
        switch self {
        case .ready: "Ready"
        case .notConfigured: "Not configured"
        case .unavailable: "Unavailable"
        }
    }

    var detail: String? {
        switch self {
        case .ready: nil
        case .notConfigured(let reason), .unavailable(let reason): reason
        }
    }
}

/// The full surface a real provider needs. LocalMusicProvider implements it
/// against AVAudioPlayer via AppState; the streaming spikes implement only
/// availability and throw for the rest — the UI never routes playback to a
/// provider that isn't `.ready`.
protocol MusicProvider {
    var id: String { get }
    var displayName: String { get }
    var availability: ProviderAvailability { get }
    var supportsSeek: Bool { get }
    var supportsQueue: Bool { get }
    var supportsCatalogSearch: Bool { get }

    func searchCatalog(query: String) throws -> [ProviderItem]
}

/// Provider-neutral stored selection: what a catalog pick becomes on a
/// SoundSetting. Local sources don't need one; provider sources render in
/// the widget exactly like local tracks once a provider is real.
struct ProviderItem: Codable, Equatable {
    var provider: String       // "spotify" | "appleMusic" | ...
    var itemType: String       // "track" | "playlist"
    var itemId: String         // provider URI/ID — never a local path
    var title: String
    var artist: String?
    var artworkURL: String?
    var durationMs: Int?
    var album: String? = nil
    var isExplicit: Bool? = nil
}

struct ProviderError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

// MARK: - Providers

/// Local playback: the provider that actually works. Kept as a thin marker —
/// resolution and playback stay in Soundboard/AudioController, which predate
/// and outrank this abstraction for local files.
struct LocalMusicProvider: MusicProvider {
    let id = "local"
    let displayName = "Local sounds"
    let availability: ProviderAvailability = .ready
    let supportsSeek = true
    let supportsQueue = true
    let supportsCatalogSearch = false

    func searchCatalog(query: String) throws -> [ProviderItem] {
        throw ProviderError(message: "Local sounds are picked with the file/folder choosers.")
    }
}

struct SpotifyProviderSpike: MusicProvider {
    let id = "spotify"
    let displayName = "Spotify"
    let supportsSeek = true
    let supportsQueue = false
    let supportsCatalogSearch = true

    var availability: ProviderAvailability {
        if SpotifyTokenStore.load() != nil { return .ready }
        let installed = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.spotify.client") != nil
        if installed {
            return .notConfigured("Spotify Desktop fallback is ready. Connect Spotify in the catalog picker for search and device playback.")
        }
        return .notConfigured("Connect Spotify in the catalog picker for search and device playback.")
    }

    func searchCatalog(query: String) throws -> [ProviderItem] {
        throw ProviderError(message: "Spotify search runs asynchronously through SpotifyWebAPI after connection.")
    }
}

struct AppleMusicProviderSpike: MusicProvider {
    let id = "appleMusic"
    let displayName = "Apple Music"
    let supportsSeek = true
    let supportsQueue = true
    let supportsCatalogSearch = true

    var availability: ProviderAvailability {
        .unavailable("MusicKit needs a signed app bundle with the MusicKit entitlement — not possible in this unsigned dev build.")
    }

    func searchCatalog(query: String) throws -> [ProviderItem] {
        throw ProviderError(message: "Apple Music requires a signed build — see README.")
    }
}

enum MusicProviders {
    static let all: [MusicProvider] = [LocalMusicProvider(), SpotifyProviderSpike(), AppleMusicProviderSpike()]

    static var streaming: [MusicProvider] {
        all.filter { $0.id != "local" }
    }

    /// Future preset shortcuts. They perform a provider search and require
    /// user confirmation once a provider is ready — no bundled audio, ever.
    static let presets: [(state: AgentSoundState, label: String, query: String)] = [
        (.done, "Rickroll preset", "Never Gonna Give You Up"),
        (.paused, "We Are Number One preset", "We Are Number One"),
    ]
}
