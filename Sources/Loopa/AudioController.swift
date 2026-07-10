import AVFoundation

/// Thin wrapper around AVAudioPlayer for local files.
///
/// Loops manually (numberOfLoops = 0 + restart on finish) so each completed
/// loop can be counted. A different provider (e.g. Spotify) could implement
/// the same surface later: play(from:), pause(), currentTime, setVolume.
final class AudioController: NSObject, AVAudioPlayerDelegate {
    private var player: AVAudioPlayer?
    private var currentURL: URL?

    /// Called on the main queue each time the track finishes and restarts.
    var onLoopFinished: (() -> Void)?

    var currentTime: TimeInterval { player?.currentTime ?? 0 }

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
            self?.onLoopFinished?()
            p.currentTime = 0
            p.play()
        }
    }
}
