import AppKit
import Combine

/// The one custom view in Loopa's status menu: a compact Now Playing block,
/// pure AppKit (NSImageView / NSTextField / NSSlider / NSButton), sized once
/// and never resized. Playback states swap what the artwork, text, scrubber,
/// and transport *say* — playing → stopped must read as the same player
/// changing state, not as a different interface.
///
/// Everything else in the menu stays an ordinary NSMenuItem; this view keeps
/// to the menu's visual language: system background, system typography,
/// native controls, no card chrome.
final class PlayerMenuView: NSView {
    /// One stable size. The menu may stretch the width to match its widest
    /// row; the height never changes.
    static let preferredWidth: CGFloat = 300
    static let fixedHeight: CGFloat = 118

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

    init(appState: AppState) {
        self.appState = appState
        super.init(frame: NSRect(x: 0, y: 0, width: Self.preferredWidth, height: Self.fixedHeight))
        autoresizingMask = [.width] // menu width wins; height is ours
        buildLayout()
        // AppState mutates on the main queue; the async hop lands after the
        // mutation and still runs during menu tracking.
        stateSubscription = appState.objectWillChange.sink { [weak self] _ in
            DispatchQueue.main.async { self?.refresh() }
        }
        refresh()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("unused") }

    // MARK: - Menu-open lifecycle

    /// Called by the menu delegate around open/close: a half-second tick in
    /// common run-loop modes keeps the scrubber moving while the menu is up.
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

    // MARK: - Layout

    private func buildLayout() {
        artworkView.wantsLayer = true
        artworkView.layer?.cornerRadius = 6
        artworkView.layer?.masksToBounds = true
        artworkView.layer?.backgroundColor = NSColor.quaternaryLabelColor.cgColor
        artworkView.imageScaling = .scaleProportionallyUpOrDown
        artworkView.setAccessibilityLabel("Artwork")

        titleField.font = .systemFont(ofSize: 13, weight: .semibold)
        titleField.lineBreakMode = .byTruncatingMiddle
        subtitleField.font = .systemFont(ofSize: 11)
        subtitleField.textColor = .secondaryLabelColor
        subtitleField.lineBreakMode = .byTruncatingMiddle
        contextField.font = .systemFont(ofSize: 11)
        contextField.textColor = .tertiaryLabelColor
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

        configure(previousButton, symbol: "backward.end.fill", pointSize: 12,
                  action: #selector(previousPressed), label: "Previous track")
        configure(playPauseButton, symbol: "play.fill", pointSize: 17,
                  action: #selector(playPausePressed), label: "Play")
        configure(nextButton, symbol: "forward.end.fill", pointSize: 12,
                  action: #selector(nextPressed), label: "Next track")

        let textStack = NSStackView(views: [titleField, subtitleField, contextField])
        textStack.orientation = .vertical
        textStack.alignment = .leading
        textStack.spacing = 1

        let scrubberRow = NSStackView(views: [positionLabel, slider, durationLabel])
        scrubberRow.orientation = .horizontal
        scrubberRow.spacing = 6

        let transportRow = NSStackView(views: [previousButton, playPauseButton, nextButton])
        transportRow.orientation = .horizontal
        transportRow.spacing = 30

        for view in [artworkView, textStack, scrubberRow, transportRow] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }

        NSLayoutConstraint.activate([
            artworkView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            artworkView.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            artworkView.widthAnchor.constraint(equalToConstant: 48),
            artworkView.heightAnchor.constraint(equalToConstant: 48),

            textStack.leadingAnchor.constraint(equalTo: artworkView.trailingAnchor, constant: 10),
            textStack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            textStack.centerYAnchor.constraint(equalTo: artworkView.centerYAnchor),

            positionLabel.widthAnchor.constraint(equalToConstant: 34),
            durationLabel.widthAnchor.constraint(equalToConstant: 34),
            scrubberRow.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 14),
            scrubberRow.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -14),
            scrubberRow.topAnchor.constraint(equalTo: artworkView.bottomAnchor, constant: 8),

            transportRow.centerXAnchor.constraint(equalTo: centerXAnchor),
            transportRow.topAnchor.constraint(equalTo: scrubberRow.bottomAnchor, constant: 3),
            transportRow.heightAnchor.constraint(equalToConstant: 24),
        ])
    }

    private func configure(_ button: NSButton, symbol: String, pointSize: CGFloat,
                           action: Selector, label: String) {
        button.image = Self.symbol(symbol, pointSize: pointSize)
        button.isBordered = false
        button.bezelStyle = .regularSquare
        button.imagePosition = .imageOnly
        button.target = self
        button.action = action
        button.setAccessibilityLabel(label)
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

        if let art = appState.currentArtwork {
            artworkView.image = art
            artworkView.contentTintColor = nil
        } else {
            artworkView.image = Self.symbol(placeholderSymbol, pointSize: 20)
            artworkView.contentTintColor = .secondaryLabelColor
        }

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
        playPauseButton.image = Self.symbol(playing ? "pause.fill" : "play.fill", pointSize: 17)
        playPauseButton.isEnabled = playing || appState.canPlay(.done)
        playPauseButton.setAccessibilityLabel(playing ? "Pause" : "Play")
        playPauseButton.toolTip = playing
            ? "Pause"
            : (appState.stateLabel == "Stopped" ? "Resume where it stopped" : "Play the Done sound now")

        // Previous/Next only do anything for folder playlists — anywhere else
        // they would be fake controls, so they disable.
        let isPlaylist = appState.displaySetting.kind == .localFolderPlaylist
        previousButton.isEnabled = isPlaylist
        nextButton.isEnabled = isPlaylist
        previousButton.toolTip = isPlaylist ? "Previous track" : "Previous (folder playlists only)"
        nextButton.toolTip = isPlaylist ? "Next track" : "Next (folder playlists only)"
    }

    /// Third identity line: why sound is playing, or — while idle — what will
    /// happen next. Never empty, so the block reads as designed, not vacant.
    private var contextLine: String {
        if let trigger = appState.playbackTriggerLabel { return trigger }
        if !appState.data.config.doneSound.enabled { return "Done sound is off" }
        if appState.doneMemory.resumePosition > 1 { return "Stopped — resumes where it left off" }
        return "Plays when an agent finishes"
    }

    private var placeholderSymbol: String {
        switch appState.displaySetting.kind {
        case .builtInAlarm: "bell.badge"
        case .builtInPing: "bell.and.waves.left.and.right"
        default: "music.note"
        }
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
