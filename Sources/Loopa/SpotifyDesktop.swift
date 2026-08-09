import AppKit
import Foundation

/// Real Spotify support, the simplest honest way: AppleScript control of the
/// Spotify desktop app. No OAuth, no Web API, no Premium checks — if
/// Spotify.app is installed, Loopa can play an assigned track URI, pause,
/// resume, seek, set Spotify's own volume, and read now-playing metadata
/// (title/artist/duration/position/artwork URL).
///
/// Honest limitations (also surfaced in the UI/README):
///   - No catalog search (that needs Web API credentials). Tracks are
///     assigned by pasting a Spotify link/URI; metadata comes from Spotify's
///     public oEmbed endpoint at assign time and AppleScript at play time.
///   - Track-finished events can't be observed, so Loopa keeps the track on
///     Spotify's repeat and does not count loops for Spotify sounds.
///   - First control attempt triggers macOS's automation permission prompt.
enum SpotifyDesktop {
    static var isInstalled: Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.spotify.client") != nil
    }

    struct NowPlaying {
        var trackId: String
        var title: String
        var artist: String
        var durationSeconds: Double
        var positionSeconds: Double
        var artworkURL: String?
        var isPlaying: Bool
    }

    /// Outcome of a control attempt. `notAuthorized` is macOS's Automation
    /// permission saying no — callers must surface that instead of claiming
    /// playback started.
    enum CommandResult {
        case ok
        case notAuthorized
        case failed
    }

    // MARK: - Commands (blocking ~50-200ms; call off the main thread)

    /// Plays a track URI (launching Spotify if needed) and pins it on repeat
    /// so it loops like every other Loopa sound.
    static func playTrack(uri: String) -> CommandResult {
        runChecked("""
        tell application "Spotify"
            play track "\(escape(uri))"
            delay 0.2
            set repeating to true
        end tell
        """)
    }

    static func pause() {
        _ = run(guarded("pause"))
    }

    @discardableResult
    static func resume() -> CommandResult {
        runChecked(guarded("play"))
    }

    static func seek(to seconds: Double) {
        _ = run(guarded("set player position to \(max(0, seconds))"))
    }

    static func setVolume(_ volume: Int) {
        _ = run(guarded("set sound volume to \(min(100, max(0, volume)))"))
    }

    static func nowPlaying() -> NowPlaying? {
        let sep = "<<loopa>>"
        guard let raw = run("""
        if application "Spotify" is running then
            tell application "Spotify"
                if player state is not stopped then
                    set t to current track
                    return (id of t) & "\(sep)" & (name of t) & "\(sep)" & (artist of t) & "\(sep)" & (duration of t) & "\(sep)" & (player position) & "\(sep)" & (artwork url of t) & "\(sep)" & (player state as string)
                end if
            end tell
        end if
        """) else { return nil }
        let parts = raw.components(separatedBy: sep)
        guard parts.count == 7 else { return nil }
        return NowPlaying(
            trackId: parts[0],
            title: parts[1],
            artist: parts[2],
            durationSeconds: (Double(parts[3]) ?? 0) / 1000.0, // duration is ms
            positionSeconds: Double(parts[4].replacingOccurrences(of: ",", with: ".")) ?? 0,
            artworkURL: parts[5].isEmpty ? nil : parts[5],
            isPlaying: parts[6] == "playing"
        )
    }

    // MARK: - Link parsing & metadata

    /// Accepts spotify:track:ID or https://open.spotify.com/track/ID?si=… .
    static func parseTrackURI(_ input: String) -> String? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("spotify:track:") {
            let id = String(trimmed.dropFirst("spotify:track:".count))
            return id.range(of: "^[A-Za-z0-9]{10,40}$", options: .regularExpression) != nil ? trimmed : nil
        }
        if let url = URL(string: trimmed), url.host?.contains("open.spotify.com") == true {
            let parts = url.pathComponents
            if let i = parts.firstIndex(of: "track"), i + 1 < parts.count {
                let id = parts[i + 1]
                if id.range(of: "^[A-Za-z0-9]{10,40}$", options: .regularExpression) != nil {
                    return "spotify:track:\(id)"
                }
            }
        }
        return nil
    }

    /// Track metadata via Spotify's public oEmbed endpoint (no auth). Used at
    /// assign time so the picker can show what the user is confirming.
    static func fetchMetadata(uri: String) async -> ProviderItem? {
        guard uri.hasPrefix("spotify:track:") else { return nil }
        let id = uri.replacingOccurrences(of: "spotify:track:", with: "")
        guard let endpoint = URL(string: "https://open.spotify.com/oembed?url=https://open.spotify.com/track/\(id)") else { return nil }
        guard let (data, response) = try? await URLSession.shared.data(from: endpoint),
              (response as? HTTPURLResponse)?.statusCode == 200,
              let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let title = obj["title"] as? String else { return nil }
        return ProviderItem(
            provider: "spotify",
            itemType: "track",
            itemId: uri,
            title: title,
            artist: nil, // oEmbed doesn't carry the artist; AppleScript fills it at play time
            artworkURL: obj["thumbnail_url"] as? String,
            durationMs: nil
        )
    }

    // MARK: - Internals

    private static func guarded(_ command: String) -> String {
        """
        if application "Spotify" is running then
            tell application "Spotify" to \(command)
        end if
        """
    }

    private static func escape(_ s: String) -> String {
        s.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
    }

    private static func run(_ script: String) -> String? {
        let result = execute(script)
        guard result.status == 0 else { return nil }
        return result.output
    }

    private static func runChecked(_ script: String) -> CommandResult {
        let result = execute(script)
        if result.status == 0 { return .ok }
        // errAEEventNotPermitted: the user (or MDM) denied Loopa → Spotify
        // under Privacy & Security → Automation.
        if result.errorOutput.contains("-1743") { return .notAuthorized }
        return .failed
    }

    private static func execute(_ script: String) -> (status: Int32, output: String, errorOutput: String) {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        let stdout = Pipe()
        let stderr = Pipe()
        process.standardOutput = stdout
        process.standardError = stderr
        do {
            try process.run()
        } catch {
            return (-1, "", error.localizedDescription)
        }
        let outData = stdout.fileHandleForReading.readDataToEndOfFile()
        let errData = stderr.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        return (
            process.terminationStatus,
            String(data: outData, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "",
            String(data: errData, encoding: .utf8) ?? ""
        )
    }
}
