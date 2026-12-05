import AVFoundation
import AppKit
import BugeyeCore
import RecordingCore

/// How the window reaches export's `PreviewComposition` (spec §6): two closures the wiring passes, so this code
/// compiles and is tested before export's PRs land.
struct PreviewHooks {
    /// `PreviewComposition.playerItem(source:composer:)`.
    var makePlayerItem: @MainActor (_ source: URL, _ composer: any FrameComposing) async throws -> AVPlayerItem
    /// `PreviewComposition.update(_:composer:)`.
    var update: @MainActor (_ item: AVPlayerItem, _ composer: any FrameComposing) async throws -> Void
}

/// The composed video, aspect fit on black (§5.2, L7); click toggles play. With a zoom selected and paused, a yellow
/// frame marks the segment's view and dragging it sets the focus (L10).
@MainActor
final class PreviewView: NSView {
    let session: TimelineSession
    let player = AVPlayer()
    private let playerLayer = AVPlayerLayer()
    /// The yellow frame (L10), above the video: a view's own drawing sits under its sublayers (final review of #47,
    /// I3).
    let frameLayer = CAShapeLayer()
    /// While a seek before playing runs, the player's reported times are stale (final review of #47, I6).
    private var seekGeneration = 0
    private var awaitingSeek = false
    private let hooks: PreviewHooks
    private var item: AVPlayerItem?
    /// A composer arrived while the item was being made or updated: applied once that finishes (newest only).
    private var pendingComposer: (any FrameComposing)?
    private var applying = false
    private var timeObserver: Any?
    private var frameDrag: (offset: Point2D, active: Bool)?
    private var lastSeek: Double?
    private static let accent = NSColor(srgbRed: 1, green: 0.788, blue: 0.235, alpha: 1)
    /// Runs before a click: commits the caption field (claude-review on #47).
    var willInteract: @MainActor () -> Void = {}
    /// Set by `tearDown`: a player item made later is dropped (claude-review on #47).
    private var tornDown = false
    /// The `timeline` log (never caption text).
    var log: @MainActor (String) -> Void = { _ in }

    init(session: TimelineSession, hooks: PreviewHooks) {
        self.session = session
        self.hooks = hooks
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = NSColor.black.cgColor
        playerLayer.player = player
        playerLayer.videoGravity = .resizeAspect
        layer?.addSublayer(playerLayer)
        frameLayer.fillColor = nil
        frameLayer.strokeColor = Self.accent.cgColor
        frameLayer.lineWidth = 2
        frameLayer.isHidden = true
        layer?.addSublayer(frameLayer)
        player.actionAtItemEnd = .pause
        let interval = CMTime(value: 1, timescale: 30)
        timeObserver = player.addPeriodicTimeObserver(forInterval: interval, queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.playerAdvanced(time.seconds) }
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func tearDown() {
        tornDown = true
        pendingComposer = nil
        if let timeObserver { player.removeTimeObserver(timeObserver) }
        timeObserver = nil
        player.pause()
        player.replaceCurrentItem(with: nil)
    }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        playerLayer.frame = bounds
        frameLayer.frame = bounds
        CATransaction.commit()
        updateFrameLayer()
        let scale = window?.backingScaleFactor ?? 2
        session.previewPixelsChanged(
            Size2D(width: Double(bounds.width * scale).rounded(), height: Double(bounds.height * scale).rounded()))
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }

    // MARK: Composer

    func apply(_ composer: any FrameComposing) {
        guard !tornDown else { return }
        pendingComposer = composer
        guard !applying else { return }
        // Set before the task starts, so a second apply can't start a second drain (claude-review on #47).
        applying = true
        Task { await drainComposers() }
    }

    private func drainComposers() async {
        defer { applying = false }
        while !tornDown, let composer = pendingComposer {
            pendingComposer = nil
            do {
                if let item {
                    try await hooks.update(item, composer)
                } else {
                    let made = try await hooks.makePlayerItem(session.item.fileURL, composer)
                    guard !tornDown else { return }
                    item = made
                    player.replaceCurrentItem(with: made)
                    seek(to: session.playhead, force: true)
                }
            } catch {
                log("preview failed")
            }
        }
    }

    // MARK: Playback

    /// Follows the session: plays from its playhead, pauses, seeks when the playhead moved while paused.
    func sync() {
        if session.isPlaying {
            if player.rate == 0, !awaitingSeek { seekThenPlay() }
        } else {
            if player.rate != 0 { player.pause() }
            if awaitingSeek {
                awaitingSeek = false
                seekGeneration += 1
            }
            seek(to: session.playhead, force: false)
        }
        updateFrameLayer()
    }

    /// Plays once the seek to the playhead is done, so a time from before the seek can't stop playback at once.
    private func seekThenPlay() {
        seekGeneration += 1
        let generation = seekGeneration
        awaitingSeek = true
        lastSeek = session.playhead
        player.seek(
            to: CMTime(seconds: session.playhead, preferredTimescale: 600), toleranceBefore: .zero,
            toleranceAfter: .zero
        ) { _ in
            Task { @MainActor [weak self] in self?.seekFinished(generation) }
        }
    }

    private func seekFinished(_ generation: Int) {
        guard generation == seekGeneration, awaitingSeek, !tornDown else { return }
        awaitingSeek = false
        if session.isPlaying { player.play() }
    }

    private func seek(to t: Double, force: Bool) {
        guard force || lastSeek != t else { return }
        lastSeek = t
        player.seek(
            to: CMTime(seconds: t, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
    }

    private func playerAdvanced(_ t: Double) {
        guard session.isPlaying, !awaitingSeek, t.isFinite else { return }
        lastSeek = t
        session.playbackAdvanced(to: t)
    }

    // MARK: Yellow frame (L10)

    private var videoRect: Rect2D {
        ZoomFrameGeometry.aspectFit(
            session.document.geometry.pixelSize,
            in: Rect2D(x: 0, y: 0, width: Double(bounds.width), height: Double(bounds.height)))
    }

    private var pointsToView: Double {
        let area = session.document.geometry.pointSize
        return area.width > 0 ? videoRect.size.width / area.width : 0
    }

    /// The frame in view coordinates, when shown.
    var frameRect: NSRect? {
        guard session.showsZoomFrame, let zoom = session.selectedZoom else { return nil }
        let rect = ZoomFrameGeometry.viewRect(of: zoom, area: session.document.geometry.pointSize)
        let video = videoRect
        let scale = pointsToView
        return NSRect(
            x: video.origin.x + rect.origin.x * scale, y: video.origin.y + rect.origin.y * scale,
            width: rect.size.width * scale, height: rect.size.height * scale)
    }

    func updateFrameLayer() {
        guard let rect = frameRect else {
            frameLayer.isHidden = true
            return
        }
        // The layer's coordinates follow the view's when AppKit flips the backing layer; otherwise flip here.
        var shown = rect.insetBy(dx: 1, dy: 1)
        if layer?.isGeometryFlipped == false { shown.origin.y = bounds.height - shown.maxY }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        frameLayer.path = CGPath(rect: shown, transform: nil)
        frameLayer.isHidden = false
        CATransaction.commit()
    }

    /// Points in the area for a view point.
    private func areaPoint(_ point: NSPoint) -> Point2D {
        let video = videoRect
        let scale = pointsToView
        guard scale > 0 else { return Point2D(x: 0, y: 0) }
        return Point2D(x: (Double(point.x) - video.origin.x) / scale, y: (Double(point.y) - video.origin.y) / scale)
    }

    override func mouseDown(with event: NSEvent) {
        willInteract()
        let point = convert(event.locationInWindow, from: nil)
        if let rect = frameRect, rect.contains(point), let zoom = session.selectedZoom {
            let view = ZoomFrameGeometry.viewRect(of: zoom, area: session.document.geometry.pointSize)
            let center = Point2D(x: view.origin.x + view.size.width / 2, y: view.origin.y + view.size.height / 2)
            let grabbed = areaPoint(point)
            frameDrag = (Point2D(x: center.x - grabbed.x, y: center.y - grabbed.y), false)
            session.beginDrag()
            return
        }
        session.togglePlay()
    }

    override func mouseDragged(with event: NSEvent) {
        guard let drag = frameDrag else { return }
        let point = areaPoint(convert(event.locationInWindow, from: nil))
        frameDrag?.active = true
        let center = Point2D(x: point.x + drag.offset.x, y: point.y + drag.offset.y)
        let scale = session.selectedZoom?.scale ?? 1
        session.dragFocus(
            to: ZoomFrameGeometry.focus(center: center, area: session.document.geometry.pointSize, scale: scale))
        updateFrameLayer()
    }

    override func mouseUp(with event: NSEvent) {
        guard frameDrag != nil else { return }
        frameDrag = nil
        session.endDrag()
        updateFrameLayer()
    }
}
