import AppKit
import BugeyeCore
import RecordingCore

/// The ruler, the filmstrip with its trim handles, the Zoom and Captions lanes and the playhead (§5.2), drawn from
/// `TimelineLayout`; a 64 pt label column on the left. Mouse input goes to the session (§5.2 Mouse).
@MainActor
final class LanesView: NSView {
    private enum Drag {
        case playhead
        case trim(BlockEdge)
        case zoom(UUID, BlockHit, grab: Double, original: MediaRange)
        case caption(UUID, BlockHit, grab: Double, original: MediaRange)
    }

    private enum Lane { case ruler, video, zoom, captions }

    let session: TimelineSession
    let filmstrip: FilmstripLoader
    /// Runs before any click changes the selection: commits the caption field (claude-review on #47).
    var willInteract: @MainActor () -> Void = {}
    private(set) var layout: TimelineLayout
    private var drag: Drag?

    static let height = TimelineWindowLayout.lanesHeight
    private static let accent = NSColor(srgbRed: 1, green: 0.788, blue: 0.235, alpha: 1)

    init(session: TimelineSession, filmstrip: FilmstripLoader) {
        self.session = session
        self.filmstrip = filmstrip
        layout = TimelineLayout(duration: session.document.duration, width: 0)
        super.init(frame: .zero)
        wantsLayer = true
        filmstrip.onFrame = { [weak self] in self?.needsDisplay = true }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { false }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        layout.width = max(0, Double(newSize.width) - TimelineWindowLayout.labelColumnWidth)
        layout = layout.clamped()
    }

    func refresh() {
        layout.duration = session.document.duration
        needsDisplay = true
    }

    // MARK: View zoom (View ▸ Zoom In / Zoom Out / Zoom to Fit)

    func zoomIn() { setLayout(layout.zoomedIn(anchor: session.playhead)) }
    func zoomOut() { setLayout(layout.zoomedOut(anchor: session.playhead)) }
    func zoomToFit() { setLayout(layout.fitted()) }

    private func setLayout(_ new: TimelineLayout) {
        layout = new.clamped()
        needsDisplay = true
    }

    override func scrollWheel(with event: NSEvent) {
        let delta =
            abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) ? event.scrollingDeltaX : event.scrollingDeltaY
        guard layout.zoom > 1 else { return super.scrollWheel(with: event) }
        layout.scroll -= Double(delta)
        layout = layout.clamped()
        needsDisplay = true
    }

    // MARK: Geometry

    private func laneRect(_ lane: Lane) -> NSRect {
        let x = CGFloat(TimelineWindowLayout.labelColumnWidth)
        let width = max(0, bounds.width - x)
        var y: CGFloat = 0
        let heights: [(Lane, Double)] = [
            (.ruler, TimelineWindowLayout.rulerHeight), (.video, TimelineWindowLayout.videoLaneHeight),
            (.zoom, TimelineWindowLayout.zoomLaneHeight), (.captions, TimelineWindowLayout.captionsLaneHeight),
        ]
        for (candidate, height) in heights {
            if candidate == lane { return NSRect(x: x, y: y, width: width, height: CGFloat(height)) }
            y += CGFloat(height)
        }
        return .zero
    }

    private func viewX(_ t: Double) -> CGFloat { CGFloat(TimelineWindowLayout.labelColumnWidth + layout.x(for: t)) }
    private func laneX(_ point: NSPoint) -> Double { Double(point.x) - TimelineWindowLayout.labelColumnWidth }

    private func lane(at point: NSPoint) -> Lane? {
        for lane in [Lane.ruler, .video, .zoom, .captions] where laneRect(lane).contains(point) { return lane }
        return nil
    }

    // MARK: Drawing

    override func draw(_ dirtyRect: NSRect) {
        NSColor(white: 0.1, alpha: 1).setFill()
        bounds.fill()
        drawLabels()
        drawRuler()
        drawFilmstrip()
        drawBlocks(
            session.document.zoom.map {
                ($0.id, $0.range, TimelineStrings.zoomLabel(scale: $0.scale, followsPointer: $0.followsPointer))
            },
            in: laneRect(.zoom), fill: Self.accent.withAlphaComponent(0.35), border: Self.accent,
            selected: { self.session.selection == .zoom($0) })
        drawBlocks(
            session.document.captions.map {
                ($0.id, $0.range, $0.text.isEmpty ? TimelineStrings.emptyCaption : $0.text)
            },
            in: laneRect(.captions), fill: NSColor.white.withAlphaComponent(0.12), border: nil,
            selected: { self.session.selection == .caption($0) })
        drawOutsideTrim()
        drawTrimHandles()
        drawPlayhead()
    }

    private func drawLabels() {
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor,
        ]
        for (lane, title) in [
            (Lane.video, TimelineStrings.videoLane), (.zoom, TimelineStrings.zoomLane),
            (.captions, TimelineStrings.captionsLane),
        ] {
            let rect = laneRect(lane)
            (title as NSString).draw(at: NSPoint(x: 8, y: rect.midY - 7), withAttributes: attributes)
        }
    }

    private func drawRuler() {
        let rect = laneRect(.ruler)
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular),
            .foregroundColor: NSColor.secondaryLabelColor,
        ]
        NSColor.white.withAlphaComponent(0.3).setFill()
        for tick in layout.ticks() {
            let x = viewX(tick)
            guard x >= rect.minX - 1 else { continue }
            NSRect(x: x, y: rect.maxY - 6, width: 1, height: 6).fill()
            (TimelineTime.rulerText(seconds: tick) as NSString).draw(
                at: NSPoint(x: x + 3, y: rect.minY + 2), withAttributes: attributes)
        }
    }

    private func drawFilmstrip() {
        let rect = laneRect(.video)
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: rect).addClip()
        let spacing = CGFloat(TimelineLayout.filmstripSpacing)
        for t in layout.filmstripTimes() {
            let x = viewX(t)
            guard let image = filmstrip.frame(at: t) else { continue }
            // Aspect fit in the 80 pt cell (final review of #47, M7).
            let cell = NSRect(x: x, y: rect.minY, width: spacing, height: rect.height)
            let fit = ZoomFrameGeometry.aspectFit(
                Size2D(width: Double(image.width), height: Double(image.height)),
                in: Rect2D(
                    x: Double(cell.minX), y: Double(cell.minY), width: Double(cell.width), height: Double(cell.height)))
            NSImage(cgImage: image, size: .zero).draw(
                in: NSRect(x: fit.origin.x, y: fit.origin.y, width: fit.size.width, height: fit.size.height))
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawBlocks(
        _ blocks: [(UUID, MediaRange, String)], in rect: NSRect, fill: NSColor, border: NSColor?,
        selected: (UUID) -> Bool
    ) {
        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: rect).addClip()
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.white,
            .paragraphStyle: {
                let style = NSMutableParagraphStyle()
                style.lineBreakMode = .byTruncatingTail
                return style
            }(),
        ]
        for (id, range, label) in blocks {
            let x0 = viewX(range.start)
            let x1 = viewX(range.end)
            let block = NSRect(x: x0, y: rect.minY + 3, width: max(1, x1 - x0), height: rect.height - 6)
            fill.setFill()
            block.fill()
            if let border {
                border.setStroke()
                let path = NSBezierPath(rect: block.insetBy(dx: 0.5, dy: 0.5))
                path.lineWidth = 1
                path.stroke()
            }
            if selected(id) {
                NSColor.white.setStroke()
                let path = NSBezierPath(rect: block.insetBy(dx: 1, dy: 1))
                path.lineWidth = 2
                path.stroke()
            }
            (label as NSString).draw(
                with: block.insetBy(dx: 4, dy: (block.height - 14) / 2), options: [.usesLineFragmentOrigin],
                attributes: attributes)
        }
        NSGraphicsContext.restoreGraphicsState()
    }

    private func drawOutsideTrim() {
        // Every lane, the ruler included (§5.2; final review of #47, M6).
        let top = laneRect(.ruler).minY
        let bottom = laneRect(.captions).maxY
        let left = CGFloat(TimelineWindowLayout.labelColumnWidth)
        NSColor.black.withAlphaComponent(0.5).setFill()
        let start = viewX(session.document.trim.start)
        let end = viewX(session.document.trim.end)
        if start > left { NSRect(x: left, y: top, width: start - left, height: bottom - top).fill() }
        if end < bounds.maxX { NSRect(x: end, y: top, width: bounds.maxX - end, height: bottom - top).fill() }
    }

    private func trimHandleRects() -> (start: NSRect, end: NSRect) {
        let rect = laneRect(.video)
        let width = CGFloat(TimelineLayout.trimHandleWidth)
        let start = viewX(session.document.trim.start)
        let end = viewX(session.document.trim.end)
        return (
            NSRect(x: start, y: rect.minY, width: width, height: rect.height),
            NSRect(x: end - width, y: rect.minY, width: width, height: rect.height)
        )
    }

    private func drawTrimHandles() {
        Self.accent.setFill()
        let handles = trimHandleRects()
        NSBezierPath(roundedRect: handles.start, xRadius: 2, yRadius: 2).fill()
        NSBezierPath(roundedRect: handles.end, xRadius: 2, yRadius: 2).fill()
    }

    private func drawPlayhead() {
        let x = viewX(session.playhead)
        guard x >= CGFloat(TimelineWindowLayout.labelColumnWidth) - 1 else { return }
        NSColor.white.setFill()
        NSRect(x: x, y: 0, width: 1, height: bounds.height).fill()
        let handle = NSBezierPath()
        let ruler = laneRect(.ruler)
        handle.move(to: NSPoint(x: x - 5, y: ruler.minY))
        handle.line(to: NSPoint(x: x + 6, y: ruler.minY))
        handle.line(to: NSPoint(x: x + 0.5, y: ruler.minY + 8))
        handle.close()
        handle.fill()
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let lane = lane(at: point) else { return }
        willInteract()
        let t = layout.time(at: laneX(point))
        switch lane {
        case .ruler:
            drag = .playhead
            session.movePlayhead(to: t)
        case .video:
            let handles = trimHandleRects()
            if handles.start.insetBy(dx: -2, dy: 0).contains(point) {
                drag = .trim(.start)
                session.beginDrag()
            } else if handles.end.insetBy(dx: -2, dy: 0).contains(point) {
                drag = .trim(.end)
                session.beginDrag()
            } else {
                drag = .playhead
                session.movePlayhead(to: t)
            }
        case .zoom:
            let blocks = session.document.zoom.map { (id: $0.id, range: $0.range) }
            guard let hit = layout.hitTest(x: laneX(point), blocks: blocks) else {
                session.select(nil)
                if event.clickCount == 2 { session.addZoom(at: t) }
                return
            }
            let id = Self.id(of: hit)
            session.select(.zoom(id))
            guard let range = session.document.zoom.first(where: { $0.id == id })?.range else { return }
            drag = .zoom(id, hit, grab: t - range.start, original: range)
            session.beginDrag()
        case .captions:
            let blocks = session.document.captions.map { (id: $0.id, range: $0.range) }
            guard let hit = layout.hitTest(x: laneX(point), blocks: blocks) else {
                session.select(nil)
                if event.clickCount == 2 { session.addCaption(at: t) }
                return
            }
            let id = Self.id(of: hit)
            session.select(.caption(id))
            guard let range = session.document.captions.first(where: { $0.id == id })?.range else { return }
            drag = .caption(id, hit, grab: t - range.start, original: range)
            session.beginDrag()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let t = layout.time(at: laneX(point))
        switch drag {
        case .playhead:
            session.movePlayhead(to: t)
        case .trim(let edge):
            session.dragTrim(edge, to: layout.snap(t, to: [session.playhead]))
        case .zoom(let id, let hit, let grab, let original):
            let targets = snapTargets(excluding: id, in: session.document.zoom.map { ($0.id, $0.range) })
            switch hit {
            case .body:
                let start = snappedStart(t - grab, length: original.duration, targets: targets)
                session.dragZoom(id, moveTo: start)
            case .edge(_, let edge):
                session.dragZoom(id, edge: edge, to: layout.snap(t, to: targets))
            }
        case .caption(let id, let hit, let grab, let original):
            let targets = snapTargets(excluding: id, in: session.document.captions.map { ($0.id, $0.range) })
            switch hit {
            case .body:
                let start = snappedStart(t - grab, length: original.duration, targets: targets)
                session.dragCaption(id, moveTo: start)
            case .edge(_, let edge):
                session.dragCaption(id, edge: edge, to: layout.snap(t, to: targets))
            }
        case nil:
            break
        }
    }

    override func mouseUp(with event: NSEvent) {
        switch drag {
        case .trim, .zoom, .caption: session.endDrag()
        case .playhead, nil: break
        }
        drag = nil
    }

    /// The playhead, the trim and the other blocks' edges (§5.2: edges snap within 6 pt).
    private func snapTargets(excluding id: UUID, in blocks: [(UUID, MediaRange)]) -> [Double] {
        var targets = [session.playhead, session.document.trim.start, session.document.trim.end]
        for (other, range) in blocks where other != id { targets += [range.start, range.end] }
        return targets
    }

    /// A moved block's start, snapped by whichever of its edges is nearer a target.
    private func snappedStart(_ start: Double, length: Double, targets: [Double]) -> Double {
        let byStart = layout.snap(start, to: targets)
        if byStart != start { return byStart }
        let byEnd = layout.snap(start + length, to: targets)
        return byEnd - length
    }

    private static func id(of hit: BlockHit) -> UUID {
        switch hit {
        case .body(let id), .edge(let id, _): id
        }
    }
}
