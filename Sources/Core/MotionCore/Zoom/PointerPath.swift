import BugeyeCore

/// The pointer over time (spec §4): every move, down, up and scroll point, in time order, interpolated linearly.
/// Before the first sample it is the area's centre; after the last, the last sample.
public struct PointerPath: Sendable {
    public struct Sample: Hashable, Sendable {
        public var t: Double
        public var point: Point2D
    }

    public let area: Size2D
    /// In time order; at most one sample per time (the last line at that time).
    public let samples: [Sample]

    public init(timeline: TimelineFile?, area: Size2D) {
        self.init(lines: ZoomInputs.sortedLines(timeline), area: area)
    }

    init(lines: [TimelineLine], area: Size2D) {
        self.area = area
        var samples: [Sample] = []
        for line in lines {
            let point: Point2D
            switch line.event {
            case .move(let p): point = p
            case .down(_, _, let p, _): point = p
            case .up(_, _, let p): point = p
            case .scroll(let p, _, _): point = p
            default: continue
            }
            let sample = Sample(t: Double(line.t) / 1000, point: point)
            if let last = samples.last, last.t == sample.t {
                samples[samples.count - 1] = sample
            } else {
                samples.append(sample)
            }
        }
        self.samples = samples
        var length = 0.0
        var cumulative: [Double] = []
        cumulative.reserveCapacity(samples.count)
        for (i, sample) in samples.enumerated() {
            if i > 0 { length += FastMotion.distance(samples[i - 1].point, sample.point) }
            cumulative.append(length)
        }
        self.cumulative = cumulative
    }

    /// cumulative[i]: the path length from the first sample to sample i.
    let cumulative: [Double]

    public var centre: Point2D { Point2D(x: area.width / 2, y: area.height / 2) }

    /// The pointer at `t`.
    public func point(at t: Double) -> Point2D {
        guard let first = samples.first else { return centre }
        if t < first.t { return centre }
        return interpolated(at: t)
    }

    /// Like `point(at:)`, but the first sample (not the centre) before it: no jump from the centre.
    func trackedPoint(at t: Double) -> Point2D {
        guard let first = samples.first else { return centre }
        if t <= first.t { return first.point }
        return interpolated(at: t)
    }

    /// The index of the last sample at or before `t`, or nil before the first.
    func index(atOrBefore t: Double) -> Int? {
        var low = 0
        var high = samples.count - 1
        guard high >= 0, samples[0].t <= t else { return nil }
        while low < high {
            let mid = (low + high + 1) / 2
            if samples[mid].t <= t { low = mid } else { high = mid - 1 }
        }
        return low
    }

    private func interpolated(at t: Double) -> Point2D {
        guard let i = index(atOrBefore: t) else { return samples[0].point }
        guard i + 1 < samples.count else { return samples[i].point }
        let a = samples[i]
        let b = samples[i + 1]
        let u = (t - a.t) / (b.t - a.t)
        return Point2D(x: a.point.x + (b.point.x - a.point.x) * u, y: a.point.y + (b.point.y - a.point.y) * u)
    }
}

/// What the zoom planner reads from a timeline (spec §4): anchors, breaks, scrolls and shortcuts.
public struct ZoomInputs: Sendable {
    public struct Anchor: Hashable, Sendable {
        public var t: Double
        public var point: Point2D
        /// The clicked element's frame, when the timeline has one for this click.
        public var elementFrame: Rect2D?

        public init(t: Double, point: Point2D, elementFrame: Rect2D? = nil) {
            self.t = t
            self.point = point
            self.elementFrame = elementFrame
        }
    }

    public struct Scroll: Hashable, Sendable {
        public var t: Double
        public var point: Point2D

        public init(t: Double, point: Point2D) {
            self.t = t
            self.point = point
        }
    }

    public let area: Size2D
    public let pointer: PointerPath
    /// Left and right downs inside [0, W] × [0, H], in time order.
    public let anchors: [Anchor]
    /// `pause` and `focus` line times, in order.
    public let breaks: [Double]
    public let scrolls: [Scroll]
    /// `key` line times.
    public let keys: [Double]

    public init(timeline: TimelineFile?, area: Size2D) {
        self.area = area
        let lines = Self.sortedLines(timeline)
        pointer = PointerPath(lines: lines, area: area)
        var frames: [Int: Rect2D] = [:]
        for line in lines {
            if case .element(let click, let element) = line.event { frames[click] = element.frame }
        }
        var anchors: [Anchor] = []
        var breaks: [Double] = []
        var scrolls: [Scroll] = []
        var keys: [Double] = []
        for line in lines {
            let t = Double(line.t) / 1000
            switch line.event {
            case .down(let id, let button, let p, _):
                guard button != .other, p.x >= 0, p.y >= 0, p.x <= area.width, p.y <= area.height else { continue }
                anchors.append(Anchor(t: t, point: p, elementFrame: frames[id]))
            case .pause, .focus: breaks.append(t)
            case .scroll(let p, _, _): scrolls.append(Scroll(t: t, point: p))
            case .key: keys.append(t)
            default: continue
            }
        }
        self.anchors = anchors
        self.breaks = breaks
        self.scrolls = scrolls
        self.keys = keys
    }

    /// The timeline's lines sorted by time, stable.
    static func sortedLines(_ timeline: TimelineFile?) -> [TimelineLine] {
        guard let lines = timeline?.lines else { return [] }
        if zip(lines, lines.dropFirst()).allSatisfy({ $0.t <= $1.t }) { return lines }
        return lines.enumerated().sorted { ($0.element.t, $0.offset) < ($1.element.t, $1.offset) }.map(\.element)
    }
}
