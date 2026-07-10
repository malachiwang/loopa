import AVFoundation

/// Thin wrapper around AVAudioPlayer for local files.
///
/// When a track finishes it does NOT restart itself — it reports up via
/// `onTrackFinished` and AppState decides what plays next (same track,
/// next in folder, shuffle pick). That's what makes playlists and loop
/// counting possible from one place.
final class AudioController: NSObject, AVAudioPlayerDelegate {
    private var player: AVAudioPlayer?
    private var currentURL: URL?

    /// Called on the main queue when the current track plays to its end.
    var onTrackFinished: (() -> Void)?

    var currentTime: TimeInterval { player?.currentTime ?? 0 }
    var duration: TimeInterval { player?.duration ?? 0 }
    var loadedURL: URL? { currentURL }

    /// Loads a track without playing it, so duration and the saved resume
    /// position can render on the scrubber while stopped.
    func prime(url: URL) throws {
        guard player == nil || currentURL != url else { return }
        let p = try AVAudioPlayer(contentsOf: url)
        p.delegate = self
        p.prepareToPlay()
        player = p
        currentURL = url
    }

    func play(url: URL, from position: TimeInterval, volume: Double) throws {
        if player == nil || currentURL != url {
            let p = try AVAudioPlayer(contentsOf: url)
            p.delegate = self
            p.prepareToPlay()
            player = p
            currentURL = url
        }
        guard let p = player else { return }
        p.volume = Float(volume / 100)
        if position > 0, position < p.duration {
            p.currentTime = position
        }
        p.play()
    }

    func pause() {
        player?.pause()
    }

    func seek(to position: TimeInterval) {
        guard let p = player else { return }
        p.currentTime = min(max(0, position), max(0, p.duration - 0.1))
    }

    func setVolume(_ volume: Double) {
        player?.volume = Float(volume / 100)
    }

    func unload() {
        player?.stop()
        player = nil
        currentURL = nil
    }

    func audioPlayerDidFinishPlaying(_ p: AVAudioPlayer, successfully flag: Bool) {
        DispatchQueue.main.async { [weak self] in
            self?.onTrackFinished?()
        }
    }
}
