import BugeyeCore
import Foundation

/// Where a pointer is on a lane's blocks.
public enum BlockHit: Hashable, Sendable {
    case edge(UUID, BlockEdge)
    case body(UUID)
}

/// Time ↔ x across the lanes (spec §5.2). x is in the lanes' visible coordinates: 0 is the lanes' left edge (right of
/// the label column), after `scroll`. `zoom` 1 fits the whole source in `width`.
public struct TimelineLayout: Hashable, Sendable {
    /// View ▸ Zoom In / Zoom Out multiply or divide by this.
    public static let zoomStep = 1.5
    /// Plan ruling: deeper than this shows a few frames per screen at most.
    public static let maximumZoom = 64.0
    /// Within this distance of an edge a pointer resizes; edges snap within it too.
    public static let edgeDistance = 6.0
    public static let snapDistance = 6.0
    /// The smallest gap between two ruler labels.
    public static let minimumTickSpacing = 60.0
    /// The spec's steps, then longer ones for long recordings (plan P4).
    public static let tickSteps: [Double] = [1, 5, 10, 30, 60, 120, 300, 600, 1800, 3600]
    /// One filmstrip frame every 80 pt.
    public static let filmstripSpacing = 80.0
    public static let trimHandleWidth = 8.0

    public var duration: Double
    public var width: Double
    public var zoom: Double
    public var scroll: Double

    public init(duration: Double, width: Double, zoom: Double = 1, scroll: Double = 0) {
        self.duration = duration
        self.width = width
        self.zoom = zoom
        self.scroll = scroll
    }

    public var contentWidth: Double { max(0, width) * max(1, zoom) }

    public var pointsPerSecond: Double {
        guard duration.isFinite, duration > 0 else { return 0 }
        return contentWidth / duration
    }

    public func x(for t: Double) -> Double { t * pointsPerSecond - scroll }

    /// Clamped into [0, duration].
    public func time(at x: Double) -> Double {
        guard pointsPerSecond > 0 else { return 0 }
        return min(max((x + scroll) / pointsPerSecond, 0), duration)
    }

    /// The scroll clamped into [0, contentWidth − width].
    public func clamped() -> TimelineLayout {
        var layout = self
        layout.zoom = min(max(zoom.isFinite ? zoom : 1, 1), Self.maximumZoom)
        let limit = max(0, layout.contentWidth - max(0, width))
        layout.scroll = min(max(scroll.isFinite ? scroll : 0, 0), limit)
        return layout
    }

    /// ×1.5, keeping `anchor` (default: the visible middle) under the same x.
    public func zoomedIn(anchor: Double? = nil) -> TimelineLayout { zoomed(by: Self.zoomStep, anchor: anchor) }

    /// ÷1.5, never below fit.
    public func zoomedOut(anchor: Double? = nil) -> TimelineLayout { zoomed(by: 1 / Self.zoomStep, anchor: anchor) }

    /// Back to fit.
    public func fitted() -> TimelineLayout {
        TimelineLayout(duration: duration, width: width, zoom: 1, scroll: 0)
    }

    private func zoomed(by factor: Double, anchor: Double?) -> TimelineLayout {
        let anchor = anchor ?? time(at: width / 2)
        let anchorX = x(for: anchor)
        var layout = self
        layout.zoom = min(max(zoom * factor, 1), Self.maximumZoom)
        layout.scroll = anchor * layout.pointsPerSecond - anchorX
        return layout.clamped()
    }

    /// The smallest step leaving at least 60 pt between labels; the longest step when none does; 1 s for an empty
    /// source.
    public var tickStep: Double {
        guard pointsPerSecond > 0 else { return 1 }
        return Self.tickSteps.first { $0 * pointsPerSecond >= Self.minimumTickSpacing - 1e-9 } ?? Self.tickSteps.last!
    }

    /// Every tick time from the visible start to the visible end, both included, inside [0, duration].
    public func ticks() -> [Double] {
        let step = tickStep
        let first = (time(at: 0) / step).rounded(.up)
        let last = time(at: width)
        var ticks: [Double] = []
        var index = first
        while index * step <= last + 1e-9 {
            ticks.append(index * step)
            index += 1
        }
        return ticks.isEmpty ? [0] : ticks
    }

    /// The times of the filmstrip's visible frames, one every 80 pt of content.
    public func filmstripTimes() -> [Double] {
        guard pointsPerSecond > 0 else { return [] }
        var times: [Double] = []
        var x = (scroll / Self.filmstripSpacing).rounded(.down) * Self.filmstripSpacing
        while x < min(contentWidth, scroll + width) {
            times.append(x / pointsPerSecond)
            x += Self.filmstripSpacing
        }
        return times
    }

    /// An edge within 6 pt (at most a third of a narrow block, so its middle stays a body), else a body. When two
    /// edges are as close, the block under the pointer wins.
    public func hitTest(x: Double, blocks: [(id: UUID, range: MediaRange)]) -> BlockHit? {
        var best: (hit: BlockHit, distance: Double, inside: Bool)?
        for block in blocks {
            let x0 = self.x(for: block.range.start)
            let x1 = self.x(for: block.range.end)
            let zone = min(Self.edgeDistance, (x1 - x0) / 3)
            let inside = x0 <= x && x < x1
            for (edge, edgeX) in [(BlockEdge.start, x0), (.end, x1)] {
                let distance = abs(x - edgeX)
                guard distance <= zone + 1e-9 else { continue }
                if let current = best,
                    current.distance < distance || (current.distance == distance && (current.inside || !inside))
                {
                    continue
                }
                best = (.edge(block.id, edge), distance, inside)
            }
        }
        if let best { return best.hit }
        return blocks.first { x >= self.x(for: $0.range.start) && x < self.x(for: $0.range.end) }.map { .body($0.id) }
    }

    /// The nearest target within 6 pt, else `t`.
    public func snap(_ t: Double, to targets: [Double]) -> Double {
        let nearest = targets.min { abs(x(for: $0) - x(for: t)) < abs(x(for: $1) - x(for: t)) }
        guard let nearest, abs(x(for: nearest) - x(for: t)) <= Self.snapDistance + 1e-9 else { return t }
        return nearest
    }
}

/// The window's fixed parts (spec §5.2), top to bottom: preview (the rest), transport, ruler, the three lanes,
/// status line, inspector; a label column left of the lanes.
public struct TimelineWindowLayout: Hashable, Sendable {
    public static let transportHeight = 40.0
    public static let rulerHeight = 20.0
    public static let videoLaneHeight = 52.0
    public static let zoomLaneHeight = 28.0
    public static let captionsLaneHeight = 36.0
    public static let statusHeight = 18.0
    public static let inspectorHeight = 64.0
    public static let labelColumnWidth = 64.0
    public static let defaultSize = Size2D(width: 1080, height: 720)
    public static let minimumSize = Size2D(width: 760, height: 560)

    public static let lanesHeight = rulerHeight + videoLaneHeight + zoomLaneHeight + captionsLaneHeight
    public static let fixedHeight = transportHeight + lanesHeight + statusHeight + inspectorHeight

    public var contentSize: Size2D

    public init(contentSize: Size2D) {
        self.contentSize = contentSize
    }

    /// What's left for the preview; never negative.
    public var previewHeight: Double { max(0, contentSize.height - Self.fixedHeight) }

    /// The lanes' width right of the label column; never negative.
    public var lanesWidth: Double { max(0, contentSize.width - Self.labelColumnWidth) }
}
