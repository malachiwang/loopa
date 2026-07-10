import AppKit
import AVFoundation

/// Reads embedded album artwork from local audio files (ID3/MP4 metadata).
/// Files without artwork are normal, not an error — callers fall back to the
/// built-in placeholder cover.
enum Artwork {
    /// Returns raw image bytes (Sendable); callers build the NSImage on main.
    static func loadData(from url: URL) async -> Data? {
        let asset = AVURLAsset(url: url)
        guard let metadata = try? await asset.load(.commonMetadata) else { return nil }
        let items = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: .commonIdentifierArtwork)
        for item in items {
            if let data = try? await item.load(.dataValue), NSImage(data: data) != nil {
                return data
            }
        }
        return nil
    }
}
