import AppKit
import AVFoundation

/// Track metadata read from local audio files: embedded artwork, title, and
/// artist. Files without metadata are normal, not an error — callers fall
/// back to the filename and the built-in placeholder cover.
struct TrackMetadata: Sendable {
    var artworkData: Data?
    var title: String?
    var artist: String?
}

enum Artwork {
    static func loadMetadata(from url: URL) async -> TrackMetadata {
        var result = TrackMetadata()
        let asset = AVURLAsset(url: url)
        guard let metadata = try? await asset.load(.commonMetadata) else { return result }

        let artworks = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: .commonIdentifierArtwork)
        for item in artworks {
            if let data = try? await item.load(.dataValue), NSImage(data: data) != nil {
                result.artworkData = data
                break
            }
        }
        if let item = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: .commonIdentifierTitle).first {
            result.title = try? await item.load(.stringValue)
        }
        if let item = AVMetadataItem.metadataItems(from: metadata, filteredByIdentifier: .commonIdentifierArtist).first {
            result.artist = try? await item.load(.stringValue)
        }
        return result
    }
}
