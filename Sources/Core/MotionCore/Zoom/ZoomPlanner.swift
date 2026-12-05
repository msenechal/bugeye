import BugeyeCore
import Foundation

/// The automatic zoom plan (spec §5.1) and Add Zoom (§5.4). Plan in points (Z1); every step is a function.
public enum ZoomPlanner {
    /// Clicks shown by one zoom (step 3).
    public struct Cluster: Hashable, Sendable {
        public var anchors: [ZoomInputs.Anchor]
        /// The union of the anchors' boxes.
        public var box: Rect2D
        /// The last anchor, or a later scroll or shortcut that extended the hold (Z2).
        public var lastActivity: Double
        public var firstAnchor: Double { anchors.first?.t ?? 0 }
        public var lastAnchor: Double { anchors.last?.t ?? 0 }
    }

    /// The recorded area in points. Empty when the geometry has none: then nothing is planned or added (plan P8,
    /// revised by final review I3).
    public static func area(_ geometry: VideoGeometry) -> Size2D { geometry.pointSize }

    // MARK: Step 2

    /// A 2 × clickPad square around the click, united with a small element frame (Z9), clipped to the area.
    public static func anchorBox(_ anchor: ZoomInputs.Anchor, area: Size2D) -> Rect2D {
        let bounds = Rect2D(x: 0, y: 0, width: area.width, height: area.height)
        let pad = ZoomRules.clickPad
        var box = Rect2D(x: anchor.point.x - pad, y: anchor.point.y - pad, width: 2 * pad, height: 2 * pad)
        if let frame = anchor.elementFrame?.standardized,
            frame.width <= ZoomRules.elementMaxFraction * area.width,
            frame.height <= ZoomRules.elementMaxFraction * area.height,
            let inside = frame.intersection(bounds)
        {
            box = union(box, inside)
        }
        return box.intersection(bounds) ?? Rect2D(x: anchor.point.x, y: anchor.point.y, width: 0, height: 0)
    }

    /// min(W ÷ (box.w × fitMargin), H ÷ (box.h × fitMargin)); infinite for an empty box.
    public static func fitScale(_ box: Rect2D, area: Size2D) -> Double {
        let w = box.width * ZoomRules.fitMargin
        let h = box.height * ZoomRules.fitMargin
        return min(w > 0 ? area.width / w : .infinity, h > 0 ? area.height / h : .infinity)
    }

    // MARK: Step 3

    /// Anchors grouped in time order (step 3): within `clusterGap` of the last activity, no break and no fast
    /// interval since the last anchor (plan P5), and the united box fits at `minimumScale`. Scrolls inside the
    /// cluster's viewport and shortcuts within `clusterGap` of the last activity extend it.
    public static func clusters(_ inputs: ZoomInputs, fast: [MediaRange], geometry: VideoGeometry) -> [Cluster] {
        enum Item {
            case anchor(ZoomInputs.Anchor)
            case scroll(ZoomInputs.Scroll)
            case key(Double)
            var t: Double {
                switch self {
                case .anchor(let a): a.t
                case .scroll(let s): s.t
                case .key(let t): t
                }
            }
            var order: Int {
                switch self {
                case .anchor: 0
                case .scroll: 1
                case .key: 2
                }
            }
        }
        let items = (inputs.anchors.map(Item.anchor) + inputs.scrolls.map(Item.scroll) + inputs.keys.map(Item.key))
            .enumerated()
            .sorted { ($0.element.t, $0.element.order, $0.offset) < ($1.element.t, $1.element.order, $1.offset) }
            .map(\.element)
        let area = inputs.area
        let minimum = ZoomRules.minimumScale(geometry) - 1e-9
        var result: [Cluster] = []
        var current: Cluster?
        for item in items {
            switch item {
            case .anchor(let anchor):
                let box = anchorBox(anchor, area: area)
                if var cluster = current, anchor.t - cluster.lastActivity <= ZoomRules.clusterGap,
                    !Sorted.any(inputs.breaks, after: cluster.lastAnchor, through: anchor.t),
                    !Sorted.anyStart(fast, after: cluster.lastAnchor, before: anchor.t),
                    fitScale(union(cluster.box, box), area: area) >= minimum
                {
                    cluster.anchors.append(anchor)
                    cluster.box = union(cluster.box, box)
                    cluster.lastActivity = max(cluster.lastActivity, anchor.t)
                    current = cluster
                } else {
                    if let cluster = current { result.append(cluster) }
                    current = Cluster(anchors: [anchor], box: box, lastActivity: anchor.t)
                }
            case .scroll(let scroll):
                guard var cluster = current, within(scroll.t, cluster),
                    let (scale, focus) = scaleAndFocus(cluster.box, geometry: geometry),
                    contains(viewport(scale: scale, focus: focus, area: area), scroll.point)
                else { continue }
                cluster.lastActivity = scroll.t
                current = cluster
            case .key(let t):
                guard var cluster = current, within(t, cluster) else { continue }
                cluster.lastActivity = t
                current = cluster
            }
        }
        if let cluster = current { result.append(cluster) }
        return result
    }

    private static func within(_ t: Double, _ cluster: Cluster) -> Bool {
        t >= cluster.lastActivity && t - cluster.lastActivity <= ZoomRules.clusterGap
    }

    // MARK: Step 4

    /// The largest zoom choice ≤ min(defaultZoom, fitScale), and the box's centre moved so the viewport lies
    /// inside the area; nil when no choice fits.
    public static func scaleAndFocus(_ box: Rect2D, geometry: VideoGeometry) -> (scale: Double, focus: Point2D)? {
        let area = area(geometry)
        let limit = min(geometry.defaultZoom, fitScale(box, area: area)) + 1e-9
        guard let scale = geometry.zoomChoices.filter({ $0 <= limit }).max() else { return nil }
        let centre = Point2D(x: box.minX + box.width / 2, y: box.minY + box.height / 2)
        return (scale, clampedFocus(centre, scale: scale, area: area))
    }

    /// `focus` moved so the viewport W/scale × H/scale around it lies inside the area.
    public static func clampedFocus(_ focus: Point2D, scale: Double, area: Size2D) -> Point2D {
        let halfW = area.width / max(scale, 1) / 2
        let halfH = area.height / max(scale, 1) / 2
        return Point2D(
            x: min(max(focus.x, halfW), area.width - halfW), y: min(max(focus.y, halfH), area.height - halfH))
    }

    /// The viewport W/scale × H/scale around `focus`.
    public static func viewport(scale: Double, focus: Point2D, area: Size2D) -> Rect2D {
        let w = area.width / scale
        let h = area.height / scale
        return Rect2D(x: focus.x - w / 2, y: focus.y - h / 2, width: w, height: h)
    }

    /// Edges included.
    static func contains(_ rect: Rect2D, _ p: Point2D) -> Bool {
        p.x >= rect.minX && p.x <= rect.maxX && p.y >= rect.minY && p.y <= rect.maxY
    }

    // MARK: Step 5

    /// The segment's range including its eases (step 5, Z17, plan P4), clamped to [0, duration]; nil when the
    /// cluster makes no segment.
    public static func range(
        _ cluster: Cluster, scale: Double, focus: Point2D, inputs: ZoomInputs, fast: [MediaRange], duration: Double
    ) -> MediaRange? {
        let e = ZoomRules.ease
        let first = cluster.firstAnchor
        let last = cluster.lastAnchor
        var start = max(0, first - ZoomRules.lead - e)
        var moved = true
        while moved {
            moved = false
            for interval in fast[Sorted.firstEnding(fast, atOrAfter: start)...]
            where interval.start < max(start + e, first) && interval.end > start {
                start = interval.end
                moved = true
            }
            if let line = inputs.breaks.filter({ $0 > start && $0 < first }).max() {
                start = line
                moved = true
            }
        }
        // Breaks at or after the first click (P5; final review I1, I2). Between two clicks of a cluster there are
        // none, so these are the click's own time and after the last click, even when a flick moved start past them.
        let later = inputs.breaks.filter { $0 >= first }
        if let line = later.min(), line < start + e + ZoomRules.minimumHold { return nil }
        var holdEnd = cluster.lastActivity + ZoomRules.hold
        let floor = last + ZoomRules.breakHoldFloor
        let view = viewport(scale: scale, focus: focus, area: inputs.area)
        if let flick = fast[Sorted.firstEnding(fast, atOrAfter: last)...].first(where: {
            $0.start > last && $0.start < holdEnd && leaves($0, view, inputs.pointer)
        }) {
            holdEnd = min(holdEnd, max(flick.start, floor))
        }
        if let line = later.min() { holdEnd = min(holdEnd, max(line, floor)) }
        holdEnd = max(holdEnd, start + e + ZoomRules.minimumHold)
        let range = MediaRange(start: start, end: holdEnd + e).clamped(to: MediaRange(start: 0, end: max(0, duration)))
        return range.duration >= ZoomSegment.minimumDuration - 1e-9 ? range : nil
    }

    /// The pointer is outside `view` at some sample of `interval` or at its ends.
    static func leaves(_ interval: MediaRange, _ view: Rect2D, _ pointer: PointerPath) -> Bool {
        if !contains(view, pointer.point(at: interval.start)) || !contains(view, pointer.point(at: interval.end)) {
            return true
        }
        var i = pointer.index(atOrBefore: interval.start) ?? 0
        while i < pointer.samples.count, pointer.samples[i].t <= interval.end {
            let sample = pointer.samples[i]
            if sample.t >= interval.start, !contains(view, sample.point) { return true }
            i += 1
        }
        return false
    }

    // MARK: Step 6

    /// More than `followOutside` seconds of [start + E, end − E], outside fast motion, with the pointer outside the
    /// fixed viewport, sampled at 60 Hz.
    public static func follows(
        _ range: MediaRange, scale: Double, focus: Point2D, pointer: PointerPath, fast: [MediaRange], area: Size2D
    ) -> Bool {
        let view = viewport(scale: scale, focus: focus, area: area)
        let dt = 1 / ZoomRules.sampleRate
        let from = range.start + ZoomRules.ease
        let to = range.end - ZoomRules.ease
        var outside = 0.0
        var i = 0
        var f = Sorted.firstEnding(fast, atOrAfter: from)
        while true {
            let t = from + Double(i) * dt
            if t >= to { break }
            i += 1
            while f < fast.count, fast[f].end < t { f += 1 }
            if f < fast.count, fast[f].start <= t { continue }
            if !contains(view, pointer.point(at: t)) { outside += dt }
            if outside > ZoomRules.followOutside { return true }
        }
        return false
    }

    // MARK: The plan

    /// Steps 1–7: automatic segments, sorted, non-overlapping, `RecordingEdit`-normalised.
    public static func plan(timeline: TimelineFile, geometry: VideoGeometry, duration: Double) -> [ZoomSegment] {
        let area = area(geometry)
        guard area.width > 0, area.height > 0, duration.isFinite, duration > 0 else { return [] }
        let inputs = ZoomInputs(timeline: timeline, area: area)
        guard !inputs.anchors.isEmpty else { return [] }
        let fast = FastMotion.intervals(inputs.pointer, areaWidth: area.width)
        var segments: [ZoomSegment] = []
        for cluster in clusters(inputs, fast: fast, geometry: geometry) {
            guard let (scale, focus) = scaleAndFocus(cluster.box, geometry: geometry),
                var range = range(cluster, scale: scale, focus: focus, inputs: inputs, fast: fast, duration: duration)
            else { continue }
            // Step 7: a segment starting before the previous one ends starts at that end.
            if let previous = segments.last, range.start < previous.range.end {
                range.start = previous.range.end
                if range.duration < ZoomSegment.minimumDuration - 1e-9 { continue }
            }
            let follows = follows(
                range, scale: scale, focus: focus, pointer: inputs.pointer, fast: fast, area: area)
            segments.append(
                ZoomSegment(range: range, scale: scale, focus: focus, followsPointer: follows, isAutomatic: true))
        }
        var edit = RecordingEdit(
            capture: CaptureID(UUID(uuid: (0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0))), duration: duration,
            geometry: geometry)
        edit.zoom = segments
        return edit.normalized().zoom
    }

    // MARK: Add Zoom (§5.4)

    /// A 3 s manual segment at `t`, ended at the next segment's start and at the duration; nil inside a segment or
    /// with less than `ZoomSegment.minimumDuration` free.
    public static func addZoom(at t: Double, in edit: RecordingEdit, timeline: TimelineFile?) -> ZoomSegment? {
        let area = area(edit.geometry)
        guard t.isFinite, t >= 0, edit.duration.isFinite, area.width > 0, area.height > 0 else { return nil }
        if edit.zoom.contains(where: { $0.range.contains(t) }) { return nil }
        var end = min(t + ZoomRules.addZoomLength, edit.duration)
        if let next = edit.zoom.map(\.range.start).filter({ $0 >= t }).min() { end = min(end, next) }
        guard end - t >= ZoomSegment.minimumDuration - 1e-9 else { return nil }
        let scale = edit.geometry.defaultZoom
        let pointer = PointerPath(timeline: timeline, area: area)
        let focus = clampedFocus(pointer.point(at: t + ZoomRules.ease), scale: scale, area: area)
        return ZoomSegment(
            range: MediaRange(start: t, end: end), scale: scale, focus: focus, followsPointer: false, isAutomatic: false
        )
    }

    static func union(_ a: Rect2D, _ b: Rect2D) -> Rect2D {
        let x0 = min(a.minX, b.minX)
        let y0 = min(a.minY, b.minY)
        return Rect2D(x: x0, y: y0, width: max(a.maxX, b.maxX) - x0, height: max(a.maxY, b.maxY) - y0)
    }
}

/// Binary searches over sorted, non-overlapping times and intervals.
enum Sorted {
    /// The index of the first interval whose end is ≥ `t` (intervals sorted and disjoint, so ends are sorted too).
    static func firstEnding(_ intervals: [MediaRange], atOrAfter t: Double) -> Int {
        var low = 0
        var high = intervals.count
        while low < high {
            let mid = (low + high) / 2
            if intervals[mid].end < t { low = mid + 1 } else { high = mid }
        }
        return low
    }

    /// An interval starting in (a, b).
    static func anyStart(_ intervals: [MediaRange], after a: Double, before b: Double) -> Bool {
        var low = 0
        var high = intervals.count
        while low < high {
            let mid = (low + high) / 2
            if intervals[mid].start <= a { low = mid + 1 } else { high = mid }
        }
        return low < intervals.count && intervals[low].start < b
    }

    /// A time in (a, b].
    static func any(_ times: [Double], after a: Double, through b: Double) -> Bool {
        var low = 0
        var high = times.count
        while low < high {
            let mid = (low + high) / 2
            if times[mid] <= a { low = mid + 1 } else { high = mid }
        }
        return low < times.count && times[low] <= b
    }
}
