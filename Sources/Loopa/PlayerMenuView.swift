import AppKit
import Combine

/// The visual hero of Loopa's status menu: a player-first Now Playing surface
/// hosted by one NSMenuItem, pure AppKit (NSImageView / NSTextField /
/// NSSlider / NSButton). Large artwork dominates the top; title, artist, and
/// Loopa trigger sit beneath it; then a full scrubber and prominent centered
/// transport. The native menu rows below it are the utility layer.
///
/// One fixed external size across every state — playing, stopped, idle,
/// preview, any source. Playback only changes what the regions *say*; the
/// menu may gain or lose one ordinary row (Stop Music) but this view never
/// resizes. It updates in place from AppState (no hierarchy rebuild per tick)
/// and keeps a common-run-loop-mode timer so progress moves while the menu
/// is tracking.
final class PlayerMenuView: NSView {
    static let preferredWidth: CGFloat = 312
    static let fixedHeight: CGFloat = 430
    private static let artworkSize: CGFloat = 248
    private static let hMargin: CGFloat = 20

    private let appState: AppState

    private let artworkView = NSImageView()
    private let titleField = NSTextField(labelWithString: "")
    private let subtitleField = NSTextField(labelWithString: "")
    private let contextField = NSTextField(labelWithString: "")
    private let positionLabel = NSTextField(labelWithString: "0:00")
    private let durationLabel = NSTextField(labelWithString: "–:––")
    private let slider = NSSlider()
    private let previousButton = NSButton()
    private let playPauseButton = NSButton()
    private let nextButton = NSButton()

    private var refreshTimer: Timer?
    private var isScrubbing = false
    private var stateSubscription: AnyCancellable?

    // Artwork is only re-applied when its identity changes — the per-second
    // tick must not rebuild images. `nil` token means a photo is showing.
    private var artworkToken: String?
    private var fallbackCache: [String: NSImage] = [:]

    init(appState: AppState) {
        self.appState = appState
        super.init(frame: NSRect(x: 0, y: 0, width: Self.preferredWidth, height: Self.fixedHeight))
        autoresizingMask = [.width]
        buildLayout()
        stateSubscription = appState.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.refresh() }
        }
        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("unused") }

    // MARK: - Menu-open lifecycle

    func startUpdating() {
        refresh()
        let timer = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    func stopUpdating() {
        refreshTimer?.invalidate()
        refreshTimer = nil
        isScrubbing = false
    }

    /// Baked-in label colors in the fallback art can drift when the system
    /// flips light/dark; drop the cache so it re-renders.
    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        fallbackCache.removeAll()
        artworkToken = nil
        refresh()
    }

    // MARK: - Layout

    private func buildLayout() {
        artworkView.wantsLayer = true
        artworkView.layer?.cornerRadius = 12
        artworkView.layer?.masksToBounds = true
        artworkView.layer?.borderWidth = 0.5
        artworkView.layer?.borderColor = NSColor.separatorColor.cgColor
        artworkView.imageScaling = .scaleProportionallyUpOrDown
        artworkView.setAccessibilityLabel("Artwork")

        titleField.font = .systemFont(ofSize: 15, weight: .semibold)
        titleField.alignment = .center
        titleField.lineBreakMode = .byTruncatingTail
        subtitleField.font = .systemFont(ofSize: 12)
        subtitleField.textColor = .secondaryLabelColor
        subtitleField.alignment = .center
        subtitleField.lineBreakMode = .byTruncatingTail
        contextField.font = .systemFont(ofSize: 11)
        contextField.textColor = .tertiaryLabelColor
        contextField.alignment = .center
        contextField.lineBreakMode = .byTruncatingTail

        for label in [positionLabel, durationLabel] {
            label.font = .monospacedDigitSystemFont(ofSize: 10, weight: .regular)
            label.textColor = .secondaryLabelColor
        }
        positionLabel.alignment = .right
        durationLabel.alignment = .left

        slider.controlSize = .small
        slider.target = self
        slider.action = #selector(sliderMoved)
        slider.isContinuous = true
        slider.setAccessibilityLabel("Playback position")

        configure(previousButton, symbol: "backward.end.fill", pointSize: 16,
                  action: #selector(previousPressed), label: "Previous Track",
                  size: NSSize(width: 44, height: 40))
        configure(playPauseButton, symbol: "play.fill", pointSize: 30,
                  action: #selector(playPausePressed), label: "Play",
                  size: NSSize(width: 54, height: 46))
        configure(nextButton, symbol: "forward.end.fill", pointSize: 16,
                  action: #selector(nextPressed), label: "Next Track",
                  size: NSSize(width: 44, height: 40))

        let textStack = NSStackView(views: [titleField, subtitleField, contextField])
        textStack.orientation = .vertical
        textStack.alignment = .centerX
        textStack.spacing = 2

        let scrubberRow = NSStackView(views: [positionLabel, slider, durationLabel])
        scrubberRow.orientation = .horizontal
        scrubberRow.spacing = 8
        scrubberRow.alignment = .centerY

        let transportRow = NSStackView(views: [previousButton, playPauseButton, nextButton])
        transportRow.orientation = .horizontal
        transportRow.spacing = 22
        transportRow.alignment = .centerY

        for view in [artworkView, textStack, scrubberRow, transportRow] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }

        NSLayoutConstraint.activate([
            artworkView.topAnchor.constraint(equalTo: topAnchor, constant: 14),
            artworkView.centerXAnchor.constraint(equalTo: centerXAnchor),
            artworkView.widthAnchor.constraint(equalToConstant: Self.artworkSize),
            artworkView.heightAnchor.constraint(equalToConstant: Self.artworkSize),

            textStack.topAnchor.constraint(equalTo: artworkView.bottomAnchor, constant: 12),
            textStack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.hMargin),
            textStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.hMargin),

            positionLabel.widthAnchor.constraint(equalToConstant: 32),
            durationLabel.widthAnchor.constraint(equalToConstant: 32),
            scrubberRow.leadingAnchor.constraint(equalTo: leadingAnchor, constant: Self.hMargin),
            scrubberRow.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -Self.hMargin),
            scrubberRow.topAnchor.constraint(equalTo: textStack.bottomAnchor, constant: 14),

            transportRow.centerXAnchor.constraint(equalTo: centerXAnchor),
            transportRow.topAnchor.constraint(equalTo: scrubberRow.bottomAnchor, constant: 10),
        ])
    }

    private func configure(_ button: NSButton, symbol: String, pointSize: CGFloat,
                           action: Selector, label: String, size: NSSize) {
        button.image = Self.symbol(symbol, pointSize: pointSize)
        button.isBordered = false
        button.bezelStyle = .regularSquare
        button.imagePosition = .imageOnly
        button.contentTintColor = .labelColor
        button.target = self
        button.action = action
        button.setAccessibilityLabel(label)
        button.translatesAutoresizingMaskIntoConstraints = false
        button.widthAnchor.constraint(equalToConstant: size.width).isActive = true
        button.heightAnchor.constraint(equalToConstant: size.height).isActive = true
    }

    private static func symbol(_ name: String, pointSize: CGFloat) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: pointSize, weight: .medium))
    }

    // MARK: - State → view

    private func refresh() {
        titleField.stringValue = appState.currentSoundTitle
        subtitleField.stringValue = appState.currentSoundSubtitle
        contextField.stringValue = contextLine

        updateArtwork()

        let duration = appState.playbackDuration
        let seekable = duration > 0
        slider.isEnabled = seekable
        durationLabel.stringValue = seekable ? Format.clock(duration) : "–:––"
        if !isScrubbing {
            slider.maxValue = max(duration, 0.1)
            let position = min(appState.playbackPosition, duration)
            slider.doubleValue = seekable ? position : 0
            positionLabel.stringValue = Format.clock(seekable ? position : 0)
        }

        let playing = appState.isPlaying
        playPauseButton.image = Self.symbol(playing ? "pause.fill" : "play.fill", pointSize: 30)
        playPauseButton.isEnabled = playing || appState.canPlay(.done)
        playPauseButton.setAccessibilityLabel(playing ? "Pause" : "Play")
        playPauseButton.toolTip = playing
            ? "Pause"
            : (appState.stateLabel == "Stopped" ? "Resume where it stopped" : "Play the Done sound now")

        // The transport always reads as a full three-button player. Skip is
        // only genuine for a multi-track folder playlist — a single file,
        // Loopa Ping, or a single pinned Spotify track has nothing to skip to,
        // so Previous/Next stay visible but dim (no fake skips), exactly like
        // a native player showing a single track.
        let canSkip = appState.displaySetting.kind == .localFolderPlaylist
        for button in [previousButton, nextButton] {
            button.isEnabled = canSkip
            button.contentTintColor = canSkip ? .labelColor : .tertiaryLabelColor
        }
        previousButton.toolTip = canSkip ? "Previous track" : "No previous track for this sound"
        nextButton.toolTip = canSkip ? "Next track" : "No next track for this sound"
    }

    private func updateArtwork() {
        if let art = appState.currentArtwork {
            if artworkToken != nil || artworkView.image !== art {
                artworkView.image = art
                artworkView.contentTintColor = nil
                artworkToken = nil
            }
            return
        }
        let kind = appState.displaySetting.kind
        let key = fallbackKey(for: kind)
        guard artworkToken != key else { return }
        artworkToken = key
        artworkView.contentTintColor = nil
        if let cached = fallbackCache[key] {
            artworkView.image = cached
        } else {
            let image = FallbackArtwork.image(for: kind, size: Self.artworkSize, appearance: effectiveAppearance)
            fallbackCache[key] = image
            artworkView.image = image
        }
    }

    private func fallbackKey(for kind: SoundSourceKind) -> String {
        "fallback:\(kind.rawValue):\(effectiveAppearance.name.rawValue)"
    }

    /// Third identity line: why sound is playing, or — while idle — what will
    /// happen next. Never empty, so the block reads as designed, not vacant.
    private var contextLine: String {
        if let trigger = appState.playbackTriggerLabel { return trigger }
        if !appState.data.config.doneSound.enabled { return "Done sound is off" }
        if appState.doneMemory.resumePosition > 1 { return "Stopped — resumes where it left off" }
        return "Plays when an agent finishes"
    }

    // MARK: - Actions

    @objc private func playPausePressed() {
        appState.togglePlayPause()
        refresh()
    }

    @objc private func previousPressed() {
        appState.previousTrack()
        refresh()
    }

    @objc private func nextPressed() {
        appState.skip()
        refresh()
    }

    /// Continuous slider action: while dragging, only the time label follows
    /// (one seek per tick would hammer the Spotify API); the actual seek
    /// happens once on release. Keyboard adjustment seeks immediately.
    @objc private func sliderMoved() {
        positionLabel.stringValue = Format.clock(slider.doubleValue)
        switch NSApp.currentEvent?.type {
        case .leftMouseDown, .leftMouseDragged:
            isScrubbing = true
        default:
            isScrubbing = false
            appState.seek(to: slider.doubleValue)
        }
    }
}

// MARK: - Fallback artwork

/// Drawn cover art for sounds with no embedded/remote artwork: a restrained
/// equalizer motif on a soft neutral field, so the large artwork slot reads
/// as intentional art rather than a gray tile with a floating symbol. One
/// bar carries Loopa's orange signal for the built-in sounds.
private enum FallbackArtwork {
    static func image(for kind: SoundSourceKind, size: CGFloat, appearance: NSAppearance) -> NSImage {
        let dark = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        let image = NSImage(size: NSSize(width: size, height: size))
        image.lockFocus()
        defer { image.unlockFocus() }

        let rect = NSRect(x: 0, y: 0, width: size, height: size)
        let top = dark ? NSColor(calibratedWhite: 0.26, alpha: 1) : NSColor(calibratedWhite: 0.94, alpha: 1)
        let bottom = dark ? NSColor(calibratedWhite: 0.16, alpha: 1) : NSColor(calibratedWhite: 0.86, alpha: 1)
        NSGradient(starting: top, ending: bottom)?.draw(in: rect, angle: -90)

        // Symmetric equalizer bars, tallest in the center.
        let heights: [CGFloat] = [0.34, 0.52, 0.74, 1.0, 0.74, 0.52, 0.34]
        let signalIndex = 3
        let barWidth = size * 0.052
        let gap = size * 0.05
        let totalWidth = CGFloat(heights.count) * barWidth + CGFloat(heights.count - 1) * gap
        let maxBar = size * 0.42
        let baseColor = dark ? NSColor(calibratedWhite: 1, alpha: 0.55) : NSColor(calibratedWhite: 0, alpha: 0.5)

        var x = (size - totalWidth) / 2
        for (i, h) in heights.enumerated() {
            let barHeight = maxBar * h
            let barRect = NSRect(x: x, y: (size - barHeight) / 2, width: barWidth, height: barHeight)
            let path = NSBezierPath(roundedRect: barRect, xRadius: barWidth / 2, yRadius: barWidth / 2)
            let isSignal = i == signalIndex && (kind == .builtInPing || kind == .builtInAlarm)
            (isSignal ? NSColor.systemOrange.withAlphaComponent(0.85) : baseColor).setFill()
            path.fill()
            x += barWidth + gap
        }
        return image
    }
}
