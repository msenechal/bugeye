import BugeyeCore
import Foundation

/// Builds a `TimelineFile` in memory (contracts A8): times in seconds, points in recorded-area points.
struct TimelineBuilder {
    var lines: [TimelineLine] = []
    var area: Size2D
    var scale: Double
    private var nextClick = 1

    init(area: Size2D = Size2D(width: 1440, height: 900), scale: Double = 2) {
        self.area = area
        self.scale = scale
    }

    static func ms(_ seconds: Double) -> Int { Int((seconds * 1000).rounded()) }

    mutating func add(_ t: Double, _ event: TimelineEvent) {
        lines.append(TimelineLine(t: Self.ms(t), event: event))
    }

    mutating func move(_ t: Double, _ x: Double, _ y: Double) { add(t, .move(Point2D(x: x, y: y))) }

    /// A straight move from `from` to `to` over `[t0, t1]`, at `hz` samples a second (both ends included).
    mutating func glide(_ t0: Double, _ t1: Double, from: Point2D, to: Point2D, hz: Double = 60) {
        let steps = max(1, Int(((t1 - t0) * hz).rounded()))
        for i in 0...steps {
            let u = Double(i) / Double(steps)
            move(t0 + (t1 - t0) * u, from.x + (to.x - from.x) * u, from.y + (to.y - from.y) * u)
        }
    }

    /// A down at `t` and an up 0.08 s later; with `element`, its element line. Returns the click id.
    @discardableResult
    mutating func click(
        _ t: Double, _ x: Double, _ y: Double, button: TimelineButton = .left, clicks: Int = 1,
        element: TimelineElement? = nil, status: TimelineElementStatus? = nil
    ) -> Int {
        let id = nextClick
        nextClick += 1
        let p = Point2D(x: x, y: y)
        add(t, .down(id: id, button: button, at: p, clicks: clicks))
        if let element { add(t + 0.03, .element(click: id, element)) }
        if let status { add(t + 0.03, .elementStatus(click: id, status)) }
        add(t + 0.08, .up(id: id, button: button, at: p))
        return id
    }

    mutating func scroll(_ t: Double, _ x: Double, _ y: Double, dy: Double = -20) {
        add(t, .scroll(at: Point2D(x: x, y: y), dx: 0, dy: dy))
    }

    mutating func key(_ t: Double, _ key: String, _ modifiers: Set<TimelineModifier>) {
        add(t, .key(TimelineKey(key: key, modifiers: modifiers)!))
    }

    mutating func focus(_ t: Double, app: String, name: String) {
        add(t, .focus(app: app, name: name, window: nil, frame: nil))
    }

    mutating func pause(_ t: Double) { add(t, .pause) }
    mutating func resume(_ t: Double) { add(t, .resume) }

    var geometry: VideoGeometry {
        VideoGeometry(
            pixelSize: Size2D(width: area.width * scale, height: area.height * scale), pointSize: area, frameRate: 60)
    }

    func file(kind: TimelineHeader.Target.Kind = .area) -> TimelineFile {
        let header = TimelineHeader(
            take: UUID(uuidString: "00000000-0000-0000-0000-000000000001")!,
            startedAt: Date(timeIntervalSince1970: 1_800_000_000),
            target: TimelineHeader.Target(
                kind: kind, display: DisplayID(1), scale: scale, window: nil,
                area: Rect2D(x: 0, y: 0, width: area.width, height: area.height)),
            video: TimelineHeader.Video(
                width: Int(area.width * scale), height: Int(area.height * scale), fps: 60),
            cursorHz: 60, hasKeys: true, hasElements: true)
        // Stable sort by time, as a recorder writes them.
        let sorted = lines.enumerated().sorted { ($0.element.t, $0.offset) < ($1.element.t, $1.offset) }.map(\.element)
        return TimelineFile(header: header, lines: sorted)
    }
}

/// SplitMix64: a seeded generator, the same on every platform.
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
    mutating func range(_ a: Double, _ b: Double) -> Double { a + (b - a) * unit() }
}

func element(
    _ role: String, _ title: String?, subrole: String? = nil, frame: Rect2D = Rect2D(x: 0, y: 0, width: 80, height: 24)
)
    -> TimelineElement
{
    TimelineElement(role: role, subrole: subrole, title: title, frame: frame)!
}
