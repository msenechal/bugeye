import BugeyeCore
import Foundation

/// A viewport: `W/scale × H/scale` points around `centre` (spec §5.2).
public struct Camera: Hashable, Sendable {
    public var scale: Double
    public var centre: Point2D

    public init(scale: Double, centre: Point2D) {
        self.scale = scale
        self.centre = centre
    }

    public static func base(_ area: Size2D) -> Camera {
        Camera(scale: 1, centre: Point2D(x: area.width / 2, y: area.height / 2))
    }

    public func viewport(in area: Size2D) -> Rect2D { ZoomPlanner.viewport(scale: scale, focus: centre, area: area) }

    /// The centre moved so the viewport lies inside the area.
    public func clamped(to area: Size2D) -> Camera {
        Camera(scale: scale, centre: ZoomPlanner.clampedFocus(centre, scale: scale, area: area))
    }

    /// Interpolates the viewport width and the centre linearly, then clamps (§5.2).
    public static func mix(_ a: Camera, _ b: Camera, _ u: Double, area: Size2D) -> Camera {
        guard area.width > 0 else { return a }
        let wa = area.width / a.scale
        let wb = area.width / b.scale
        let w = wa + (wb - wa) * u
        let centre = Point2D(
            x: a.centre.x + (b.centre.x - a.centre.x) * u, y: a.centre.y + (b.centre.y - a.centre.y) * u)
        return Camera(scale: area.width / w, centre: centre).clamped(to: area)
    }
}

/// The camera over the whole source (spec §5.2, §5.3): eases, holds, pans and following, precomputed at 60 Hz (Z7).
public struct CameraPath: Sendable {
    /// What the camera is doing at a time.
    public enum Phase: Hashable, Sendable {
        case base
        case easeIn(Int)
        case held(Int)
        case easeOut(Int)
        /// From segment k to segment k + 1.
        case pan(Int)
    }

    /// The change in progress: from one camera to another over `length` seconds.
    public struct Transition: Hashable, Sendable {
        public var from: Camera
        public var to: Camera
        public var length: Double
    }

    public let area: Size2D
    public let duration: Double
    public let segments: [ZoomSegment]
    /// The camera at i ÷ 60 s, then at `duration`.
    public private(set) var samples: [Camera] = []
    /// Per segment: the followed centre at its start + i ÷ 60 s; empty when it doesn't follow.
    let followed: [[Point2D]]

    /// `segments` must be normalised (sorted, non-overlapping). Without `pointer`, following segments hold their
    /// focus.
    public init(segments: [ZoomSegment], area: Size2D, duration: Double, pointer: PointerPath?) {
        self.area = area
        let duration = duration.isFinite ? max(0, duration) : 0
        self.duration = duration
        self.segments = segments
        followed = segments.map { segment in
            guard segment.followsPointer, let pointer else { return [] }
            return Self.follow(segment, pointer: pointer, area: area)
        }
        let count = Int((duration * ZoomRules.sampleRate).rounded(.down)) + 1
        var samples: [Camera] = []
        samples.reserveCapacity(count + 1)
        for i in 0..<count { samples.append(Self.evaluate(Double(i) / ZoomRules.sampleRate, self)) }
        if Double(count - 1) / ZoomRules.sampleRate < duration { samples.append(Self.evaluate(duration, self)) }
        self.samples = samples
    }

    /// The camera at `t`, interpolated between the 60 Hz samples (`t` clamped into [0, duration]).
    public func camera(at t: Double) -> Camera {
        guard !samples.isEmpty else { return .base(area) }
        let t = min(max(t.isFinite ? t : 0, 0), duration)
        let position = t * ZoomRules.sampleRate
        let i = min(Int(position.rounded(.down)), samples.count - 1)
        guard i + 1 < samples.count else { return samples[i] }
        let t0 = Double(i) / ZoomRules.sampleRate
        let t1 = i + 1 == samples.count - 1 ? max(duration, t0) : Double(i + 1) / ZoomRules.sampleRate
        let u = t1 > t0 ? (t - t0) / (t1 - t0) : 0
        return Camera.mix(samples[i], samples[i + 1], min(max(u, 0), 1), area: area)
    }

    /// E_k for segment k.
    public func ease(_ k: Int) -> Double { ZoomRules.ease(forDuration: segments[k].range.duration) }

    /// Segment k pans into segment k + 1 (Z6).
    public func pansAfter(_ k: Int) -> Bool {
        k + 1 < segments.count && segments[k + 1].range.start - segments[k].range.end <= ZoomRules.panGap
    }

    public func phase(at t: Double) -> Phase {
        // The last segment starting at or before t; a pan into it or out of it is the only other candidate.
        var low = 0
        var high = segments.count
        while low < high {
            let mid = (low + high) / 2
            if segments[mid].range.start <= t { low = mid + 1 } else { high = mid }
        }
        let k = low - 1
        guard k >= 0 else { return .base }
        for j in [k - 1, k] where j >= 0 && pansAfter(j) {
            if t >= segments[j].range.end - ease(j), t <= segments[j + 1].range.start + ease(j + 1) { return .pan(j) }
        }
        let s = segments[k].range
        guard t <= s.end else { return .base }
        let pannedIn = k > 0 && pansAfter(k - 1)
        if !pannedIn, t < s.start + ease(k) { return .easeIn(k) }
        if !pansAfter(k), t > s.end - ease(k) { return .easeOut(k) }
        return .held(k)
    }

    /// The camera segment k holds at `t`: its scale and its focus or followed centre.
    public func held(_ k: Int, at t: Double) -> Camera {
        let segment = segments[k]
        var centre = segment.focus
        let path = followed[k]
        if !path.isEmpty {
            let position = max(0, (t - segment.range.start) * ZoomRules.sampleRate)
            let i = min(Int(position.rounded(.down)), path.count - 1)
            if i + 1 < path.count {
                let u = position - Double(i)
                centre = Point2D(
                    x: path[i].x + (path[i + 1].x - path[i].x) * u, y: path[i].y + (path[i + 1].y - path[i].y) * u)
            } else {
                centre = path[i]
            }
        }
        return Camera(scale: segment.scale, centre: centre).clamped(to: area)
    }

    /// The ease or pan in progress at `t`, nil while holding or at the base.
    public func transition(at t: Double) -> Transition? {
        switch phase(at: t) {
        case .base, .held: return nil
        case .easeIn(let k): return Transition(from: .base(area), to: held(k, at: t), length: ease(k))
        case .easeOut(let k): return Transition(from: held(k, at: t), to: .base(area), length: ease(k))
        case .pan(let k):
            let (from, to, length) = pan(k)
            return Transition(from: from, to: to, length: length)
        }
    }

    private func pan(_ k: Int) -> (Camera, Camera, Double) {
        let a = segments[k].range.end - ease(k)
        let b = segments[k + 1].range.start + ease(k + 1)
        return (held(k, at: a), held(k + 1, at: b), b - a)
    }

    /// The exact camera at `t` (the samples are this at 60 Hz).
    static func evaluate(_ t: Double, _ path: CameraPath) -> Camera {
        let area = path.area
        switch path.phase(at: t) {
        case .base: return .base(area)
        case .held(let k): return path.held(k, at: t)
        case .easeIn(let k):
            let u = ZoomRules.ease((t - path.segments[k].range.start) / path.ease(k))
            return Camera.mix(.base(area), path.held(k, at: t), u, area: area)
        case .easeOut(let k):
            let u = ZoomRules.ease((path.segments[k].range.end - t) / path.ease(k))
            return Camera.mix(.base(area), path.held(k, at: t), u, area: area)
        case .pan(let k):
            let (from, to, length) = path.pan(k)
            let start = path.segments[k].range.end - path.ease(k)
            let u = length > 0 ? ZoomRules.ease((t - start) / length) : 1
            return Camera.mix(from, to, u, area: area)
        }
    }

    /// §5.3: from the focus at the segment's start, every 1/60 s the centre moves toward the dead zone's target.
    static func follow(_ segment: ZoomSegment, pointer: PointerPath, area: Size2D) -> [Point2D] {
        let dt = 1 / ZoomRules.sampleRate
        let gain = 1 - exp(-dt / ZoomRules.followTimeConstant)
        let zoneX = ZoomRules.followDeadZone * area.width / segment.scale
        let zoneY = ZoomRules.followDeadZone * area.height / segment.scale
        var c = ZoomPlanner.clampedFocus(segment.focus, scale: segment.scale, area: area)
        var path = [c]
        let steps = Int((segment.range.duration * ZoomRules.sampleRate).rounded(.up))
        guard steps > 0 else { return path }
        for i in 1...steps {
            let p = pointer.point(at: segment.range.start + Double(i) * dt)
            var target = c
            if p.x > c.x + zoneX { target.x = p.x - zoneX } else if p.x < c.x - zoneX { target.x = p.x + zoneX }
            if p.y > c.y + zoneY { target.y = p.y - zoneY } else if p.y < c.y - zoneY { target.y = p.y + zoneY }
            c = Point2D(x: c.x + (target.x - c.x) * gain, y: c.y + (target.y - c.y) * gain)
            c = ZoomPlanner.clampedFocus(c, scale: segment.scale, area: area)
            path.append(c)
        }
        return path
    }
}
