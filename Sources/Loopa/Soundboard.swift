import Foundation

/// Pure sound-resolution and playlist-navigation logic for one SoundSetting.
/// AppState owns state; this owns the "which file should play" decisions.
enum Soundboard {
    static let audioExtensions: Set<String> = ["mp3", "m4a", "aac", "wav", "aiff", "aif", "flac", "caf"]

    // MARK: - Track listing

    static func tracks(in setting: SoundSetting) -> [URL] {
        guard setting.kind == .localFolderPlaylist, let folder = setting.folderPath else { return [] }
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: folder) else { return [] }
        let base = URL(fileURLWithPath: folder)
        return names
            .filter { audioExtensions.contains(($0 as NSString).pathExtension.lowercased()) }
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
            .map { base.appendingPathComponent($0) }
    }

    // MARK: - Resolution

    /// The URL this setting should play right now, given the remembered track.
    /// Returns nil when nothing playable exists (caller decides the fallback).
    static func resolve(setting: SoundSetting, memory: PlaybackMemory) -> URL? {
        switch setting.kind {
        case .builtInPing:
            return SoundLibrary.ensurePing()
        case .builtInAlarm:
            return SoundLibrary.ensureAlarm()
        case .localFile:
            guard let path = setting.filePath, FileManager.default.fileExists(atPath: path) else { return nil }
            return URL(fileURLWithPath: path)
        case .localFolderPlaylist:
            let list = tracks(in: setting)
            guard !list.isEmpty else { return nil }
            if let current = memory.trackPath, list.contains(where: { $0.path == current }) {
                return URL(fileURLWithPath: current)
            }
            return setting.playlistMode == .shuffle ? list.randomElement() : list.first
        case .spotify, .appleMusicExperimental, .spotifyFuture:
            return nil // provider playback doesn't resolve to a local URL
        }
    }

    /// The track that follows `current` when a song ends (or Skip is pressed).
    static func nextTrack(setting: SoundSetting, current: String?) -> URL? {
        step(setting: setting, current: current, direction: 1)
    }

    static func previousTrack(setting: SoundSetting, current: String?) -> URL? {
        step(setting: setting, current: current, direction: -1)
    }

    private static func step(setting: SoundSetting, current: String?, direction: Int) -> URL? {
        guard setting.kind == .localFolderPlaylist else {
            // Single sources "skip" by restarting; resolve handles that.
            return resolve(setting: setting, memory: PlaybackMemory(trackPath: nil, resumePosition: 0))
        }
        let list = tracks(in: setting)
        guard !list.isEmpty else { return nil }
        switch setting.playlistMode {
        case .repeatOne:
            // Explicit skip still moves in repeat-one; song-end restarts (caller
            // passes direction 0 semantics by just replaying resolve).
            fallthrough
        case .sequential:
            guard let current, let i = list.firstIndex(where: { $0.path == current }) else { return list.first }
            let next = (i + direction + list.count) % list.count
            return list[next]
        case .shuffle:
            if list.count == 1 { return list[0] }
            var pick = list.randomElement()!
            while pick.path == current {
                pick = list.randomElement()!
            }
            return pick
        }
    }

    /// What plays when a track finishes naturally (respects repeat-one).
    static func trackAfterFinish(setting: SoundSetting, current: String?) -> URL? {
        if setting.kind == .localFolderPlaylist, setting.playlistMode == .repeatOne, let current,
           FileManager.default.fileExists(atPath: current) {
            return URL(fileURLWithPath: current)
        }
        return nextTrack(setting: setting, current: current)
    }

    // MARK: - Labels

    static func title(for setting: SoundSetting, memory: PlaybackMemory) -> String {
        switch setting.kind {
        case .builtInPing: return SoundLibrary.pingLabel
        case .builtInAlarm: return SoundLibrary.alarmLabel
        case .localFile: return setting.fileLabel ?? "No file chosen"
        case .localFolderPlaylist:
            if let track = memory.trackPath { return (track as NSString).lastPathComponent }
            return setting.folderLabel ?? "No folder chosen"
        case .spotify: return setting.providerItem?.title ?? "No track assigned"
        case .appleMusicExperimental: return "Apple Music (blocked)"
        case .spotifyFuture: return "Spotify"
        }
    }

    /// Short menu-facing description of a setting: "Loopa Ping", "beats · Shuffle", "Off".
    static func summary(for setting: SoundSetting) -> String {
        guard setting.enabled else { return "Off" }
        switch setting.kind {
        case .builtInPing: return SoundLibrary.pingLabel
        case .builtInAlarm: return SoundLibrary.alarmLabel
        case .localFile: return setting.fileLabel ?? "No file chosen"
        case .localFolderPlaylist:
            let name = setting.folderLabel ?? "folder"
            return "\(name) · \(setting.playlistMode.label)"
        case .spotify:
            if let item = setting.providerItem { return "\(item.title) · Spotify" }
            return "Spotify · no track assigned"
        case .appleMusicExperimental: return "Apple Music (blocked)"
        case .spotifyFuture: return "Spotify"
        }
    }
}
