import Foundation

enum SpotifyAPIError: LocalizedError {
    case reconnect
    case premiumRequired
    case noActiveDevice
    case message(String)

    var errorDescription: String? {
        switch self {
        case .reconnect: "Reconnect Spotify to continue."
        case .premiumRequired: "Spotify playback control requires Spotify Premium."
        case .noActiveDevice: "No Spotify device is available. Open Spotify on this Mac, start any track, then retry."
        case .message(let text): text
        }
    }

    /// Stable, token-free category for diagnostics and the events log.
    var diagnosticCategory: String {
        switch self {
        case .reconnect: "reconnect-required"
        case .premiumRequired: "premium-required"
        case .noActiveDevice: "no-active-device"
        case .message: "request-failed"
        }
    }
}

struct SpotifyProfile { let displayName: String?; let product: String? }

final class SpotifyWebAPI {
    static let shared = SpotifyWebAPI()
    private let base = URL(string: "https://api.spotify.com/v1")!

    func search(_ query: String) async throws -> [ProviderItem] {
        let data = try await request(path: "/search", query: [.init(name: "q", value: query), .init(name: "type", value: "track"), .init(name: "limit", value: "10")])
        struct Root: Decodable { let tracks: Page }
        struct Page: Decodable { let items: [Track] }
        return try JSONDecoder().decode(Root.self, from: data).tracks.items.map(\.providerItem)
    }

    func track(id: String) async throws -> ProviderItem {
        let data = try await request(path: "/tracks/\(id)")
        return try JSONDecoder().decode(Track.self, from: data).providerItem
    }

    func profile() async throws -> SpotifyProfile {
        let data = try await request(path: "/me")
        struct Profile: Decodable { let display_name: String?; let product: String? }
        let profile = try JSONDecoder().decode(Profile.self, from: data)
        return SpotifyProfile(displayName: profile.display_name, product: profile.product)
    }

    func play(uri: String) async throws {
        let devices = try await availableDevices()
        guard let device = devices.first(where: \.is_active) ?? devices.first(where: { !$0.is_restricted }) else {
            throw SpotifyAPIError.noActiveDevice
        }
        let current = try await playback()
        let body = current?.item.itemId == uri
            ? nil
            : try JSONSerialization.data(withJSONObject: ["uris": [uri]])
        _ = try await request(path: "/me/player/play", method: "PUT", query: [.init(name: "device_id", value: device.id!)], body: body)
    }

    func pause() async throws { _ = try await request(path: "/me/player/pause", method: "PUT") }
    func seek(milliseconds: Int) async throws { _ = try await request(path: "/me/player/seek", method: "PUT", query: [.init(name: "position_ms", value: String(milliseconds))]) }
    func setVolume(_ percent: Int) async throws { _ = try await request(path: "/me/player/volume", method: "PUT", query: [.init(name: "volume_percent", value: String(percent))]) }

    func playback() async throws -> SpotifyPlayback? {
        let data = try await request(path: "/me/player", allowNoContent: true)
        guard !data.isEmpty else { return nil }
        struct Root: Decodable { let progress_ms: Int?; let is_playing: Bool; let item: Track? }
        let root = try JSONDecoder().decode(Root.self, from: data)
        guard let item = root.item else { return nil }
        return SpotifyPlayback(item: item.providerItem, positionMs: root.progress_ms ?? 0, isPlaying: root.is_playing)
    }

    func hasAvailableDevice() async throws -> Bool {
        try await availableDevices().contains { !$0.is_restricted }
    }

    private struct Device: Decodable { let id: String?; let is_active: Bool; let is_restricted: Bool }
    private func availableDevices() async throws -> [Device] {
        let data = try await request(path: "/me/player/devices")
        struct Root: Decodable { let devices: [Device] }
        return try JSONDecoder().decode(Root.self, from: data).devices.filter { $0.id != nil }
    }

    private func request(path: String, method: String = "GET", query: [URLQueryItem] = [], body: Data? = nil, allowNoContent: Bool = false) async throws -> Data {
        let token = try await SpotifyAuthManager.shared.validAccessToken()
        var components = URLComponents(url: base.appendingPathComponent(String(path.dropFirst())), resolvingAgainstBaseURL: false)!
        components.queryItems = query.isEmpty ? nil : query
        var request = URLRequest(url: components.url!)
        request.httpMethod = method
        request.httpBody = body
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        if body != nil { request.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else { throw SpotifyAPIError.message("Spotify returned an invalid response.") }
        if http.statusCode == 401 {
            await SpotifyAuthManager.shared.markReconnectNeeded()
            throw SpotifyAPIError.reconnect
        }
        if http.statusCode == 403 { throw SpotifyAPIError.premiumRequired }
        if http.statusCode == 404 { throw SpotifyAPIError.noActiveDevice }
        if http.statusCode == 204, allowNoContent { return Data() }
        guard 200..<300 ~= http.statusCode else { throw SpotifyAPIError.message("Spotify request failed (\(http.statusCode)).") }
        return data
    }
}

struct SpotifyPlayback { let item: ProviderItem; let positionMs: Int; let isPlaying: Bool }

private struct Track: Decodable {
    struct Artist: Decodable { let name: String }
    struct Album: Decodable { struct Image: Decodable { let url: String }; let name: String; let images: [Image] }
    let id: String
    let uri: String
    let name: String
    let artists: [Artist]
    let album: Album
    let duration_ms: Int
    let explicit: Bool

    var providerItem: ProviderItem {
        ProviderItem(provider: "spotify", itemType: "track", itemId: uri, title: name,
                     artist: artists.map(\.name).joined(separator: ", "), artworkURL: album.images.first?.url,
                     durationMs: duration_ms, album: album.name, isExplicit: explicit)
    }
}
