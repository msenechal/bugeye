import BugeyeCore
import Foundation
import MotionCore
import Testing

@Suite struct CameraPathTests {
    static let area = Size2D(width: 1440, height: 900)

    static func segment(
        _ start: Double, _ end: Double, scale: Double = 2, focus: Point2D = Point2D(x: 720, y: 450),
        follows: Bool = false
    ) -> ZoomSegment {
        ZoomSegment(
            range: MediaRange(start: start, end: end), scale: scale, focus: focus, followsPointer: follows,
            isAutomatic: false)
    }

    static func close(_ a: Camera, _ b: Camera, _ tolerance: Double = 1e-9) -> Bool {
        abs(a.scale - b.scale) < tolerance && abs(a.centre.x - b.centre.x) < tolerance
            && abs(a.centre.y - b.centre.y) < tolerance
    }

    @Test func outsideEverySegmentTheCameraIsTheBase() {
        let path = CameraPath(segments: [Self.segment(2, 6)], area: Self.area, duration: 10, pointer: nil)
        for t in [0.0, 1.9, 6.01, 9, 10] { #expect(path.camera(at: t) == .base(Self.area), "at \(t)") }
    }

    @Test func midSegmentTheCameraIsExactlyTheHeldOne() {
        let focus = Point2D(x: 100, y: 100)  // clamped to (360, 225) at 2×
        let path = CameraPath(segments: [Self.segment(2, 6, focus: focus)], area: Self.area, duration: 10, pointer: nil)
        for t in [2.7, 4, 5.3] {
            #expect(path.camera(at: t) == Camera(scale: 2, centre: Point2D(x: 360, y: 225)), "at \(t)")
        }
    }

    @Test func theEaseIsHalfwayAtItsMiddle() {
        let path = CameraPath(segments: [Self.segment(2, 6)], area: Self.area, duration: 10, pointer: nil)
        // ease(0.5) = 0.5: width halfway between 1440 and 720
        #expect(Self.close(path.camera(at: 2.35), Camera(scale: 1440 / 1080, centre: Point2D(x: 720, y: 450)), 1e-6))
        #expect(Self.close(path.camera(at: 5.65), Camera(scale: 1440 / 1080, centre: Point2D(x: 720, y: 450)), 1e-6))
    }

    @Test func aOneSecondSegmentEasesOverFourTenthsEachWay() {
        let path = CameraPath(segments: [Self.segment(2, 3)], area: Self.area, duration: 10, pointer: nil)
        #expect(path.ease(0) == 0.4)
        #expect(path.phase(at: 2.39) == .easeIn(0))
        #expect(path.phase(at: 2.41) == .held(0))
        #expect(path.phase(at: 2.59) == .held(0))
        #expect(path.phase(at: 2.61) == .easeOut(0))
        #expect(path.camera(at: 2.5).scale == 2)
    }

    @Test func segmentsCloseTogetherAreJoinedByAPanThatNeverReturnsTo1x() {
        let a = Self.segment(1, 4, focus: Point2D(x: 360, y: 225))
        let b = Self.segment(6, 9, focus: Point2D(x: 1080, y: 675))
        let path = CameraPath(segments: [a, b], area: Self.area, duration: 12, pointer: nil)
        #expect(path.phase(at: 5) == .pan(0))
        #expect(path.phase(at: 3.5) == .pan(0))
        #expect(path.phase(at: 6.5) == .pan(0))
        var t = 3.3
        while t <= 6.7 {
            #expect(path.camera(at: t).scale > 1.99, "at \(t)")
            t += 0.01
        }
        #expect(Self.close(path.camera(at: 3.3), Camera(scale: 2, centre: Point2D(x: 360, y: 225))))
        #expect(Self.close(path.camera(at: 6.7), Camera(scale: 2, centre: Point2D(x: 1080, y: 675))))
    }

    @Test func segmentsFurtherApartReturnTo1xBetween() {
        let path = CameraPath(
            segments: [Self.segment(1, 4), Self.segment(7.01, 9)], area: Self.area, duration: 12, pointer: nil)
        #expect(path.camera(at: 5.5) == .base(Self.area))
    }

    @Test func aPanBetweenScalesChangesTheWidthSmoothly() {
        let path = CameraPath(
            segments: [Self.segment(1, 4, scale: 1.5), Self.segment(4, 8, scale: 2.5)], area: Self.area, duration: 10,
            pointer: nil)
        #expect(path.phase(at: 4) == .pan(0))
        #expect(Self.close(path.camera(at: 3.3), Camera(scale: 1.5, centre: Point2D(x: 720, y: 450))))
        #expect(Self.close(path.camera(at: 4.7), Camera(scale: 2.5, centre: Point2D(x: 720, y: 450))))
    }

    @Test func theCameraDoesNotDependOnTheOrderTimesAreAskedFor() {
        var b = TimelineBuilder()
        b.glide(0, 8, from: Point2D(x: 100, y: 100), to: Point2D(x: 1300, y: 800))
        let pointer = PointerPath(timeline: b.file(), area: Self.area)
        let segments = [Self.segment(1, 7, follows: true)]
        let times = (0..<200).map { Double($0) * 0.05 }
        let one = CameraPath(segments: segments, area: Self.area, duration: 10, pointer: pointer)
        let forward = times.map { one.camera(at: $0) }
        let two = CameraPath(segments: segments, area: Self.area, duration: 10, pointer: pointer)
        let backward = times.reversed().map { two.camera(at: $0) }
        #expect(forward == backward.reversed())
    }

    // MARK: Following (§5.3)

    @Test func aStillPointerNeverMovesAFollowingCamera() {
        var b = TimelineBuilder()
        b.move(0, 900, 500)
        let pointer = PointerPath(timeline: b.file(), area: Self.area)
        let path = CameraPath(
            segments: [Self.segment(1, 6, follows: true)], area: Self.area, duration: 8, pointer: pointer)
        for t in stride(from: 1.7, through: 5.3, by: 0.1) {
            #expect(path.camera(at: t) == Camera(scale: 2, centre: Point2D(x: 720, y: 450)), "at \(t)")
        }
    }

    @Test func aPointerWalkingOutIsBackInsideTheViewportWithinASecond() {
        var b = TimelineBuilder()
        b.move(0, 720, 450)
        b.glide(2, 2.5, from: Point2D(x: 720, y: 450), to: Point2D(x: 1250, y: 450))  // the viewport ends at 1080
        let pointer = PointerPath(timeline: b.file(), area: Self.area)
        let path = CameraPath(
            segments: [Self.segment(1, 8, follows: true)], area: Self.area, duration: 10, pointer: pointer)
        let inside = path.camera(at: 3.5).viewport(in: Self.area)
        #expect(inside.minX <= 1250 && 1250 <= inside.maxX)
        #expect(path.camera(at: 2.5).viewport(in: Self.area).maxX < 1250)
    }

    @Test func withoutAPointerAFollowingSegmentHoldsItsFocus() {
        let path = CameraPath(
            segments: [Self.segment(1, 6, focus: Point2D(x: 500, y: 300), follows: true)], area: Self.area,
            duration: 8, pointer: nil)
        #expect(path.camera(at: 3) == Camera(scale: 2, centre: Point2D(x: 500, y: 300)))
    }

    // MARK: Continuity (Z18)

    @Test(arguments: ZoomFixtures.named.map(\.name))
    func theCameraIsContinuousOnTheFixture(_ name: String) throws {
        let f = try #require(ZoomFixtures.named.first { $0.name == name })
        let plan = ZoomPlanner.plan(timeline: f.timeline, geometry: f.geometry, duration: f.duration)
        let pointer = PointerPath(timeline: f.timeline, area: f.builder.area)
        let path = CameraPath(segments: plan, area: f.builder.area, duration: f.duration, pointer: pointer)
        // Z18 excepts only pause lines (final review M1).
        let pauses = f.timeline.lines.filter { $0.event == .pause }.map { Double($0.t) / 1000 }
        Continuity.check(path, pauses: pauses)
    }

    @Test func aOneSecond2xUserSegmentIsContinuous() {
        let path = CameraPath(
            segments: [Self.segment(2, 3, focus: Point2D(x: 100, y: 100))], area: Self.area, duration: 5,
            pointer: nil)
        Continuity.check(path, pauses: [])
        // A fixed 4 % bound fails here: the width changes by 6.25 % of W in one step at the ease's middle.
        let step = (0..<(path.samples.count - 1)).map {
            abs(1440 / path.samples[$0 + 1].scale - 1440 / path.samples[$0].scale)
        }.max()!
        #expect(step > 0.04 * 1440)
    }

    @Test func a2point5xManualSegmentIsContinuous() {
        let path = CameraPath(
            segments: [Self.segment(2, 6, scale: 2.5, focus: Point2D(x: 1400, y: 880))], area: Self.area,
            duration: 8, pointer: nil)
        Continuity.check(path, pauses: [])
    }
}

/// Z18: between consecutive 60 Hz samples, the width and the centre change by at most 3 × |Δ| ÷ (60 × S) + 0.001 W
/// of the ease or pan in progress, plus one following step.
enum Continuity {
    static func check(_ path: CameraPath, pauses: [Double], sourceLocation: SourceLocation = #_sourceLocation) {
        let area = path.area
        let w = area.width
        let dt = 1 / ZoomRules.sampleRate
        for i in 0..<(path.samples.count - 1) {
            let t0 = Double(i) * dt
            let t1 = min(Double(i + 1) * dt, path.duration)
            if pauses.contains(where: { $0 >= t0 - 1e-9 && $0 <= t1 + 1e-9 }) { continue }
            let a = path.samples[i]
            let b = path.samples[i + 1]
            var widthBound = 0.001 * w
            var centreBound = 0.001 * w
            for t in [t0, t1] {
                guard let tr = path.transition(at: t) else { continue }
                let dw = abs(w / tr.to.scale - w / tr.from.scale)
                let dc = hypot(tr.to.centre.x - tr.from.centre.x, tr.to.centre.y - tr.from.centre.y)
                widthBound = max(widthBound, 3 * dw / (ZoomRules.sampleRate * tr.length) + 0.001 * w)
                centreBound = max(centreBound, 3 * dc / (ZoomRules.sampleRate * tr.length) + 0.001 * w)
            }
            // Following: the held centre's own step.
            for t in [t0, t1] {
                let k: Int? =
                    switch path.phase(at: t) {
                    case .held(let k), .easeIn(let k), .easeOut(let k): k
                    case .pan(let k): k
                    case .base: nil
                    }
                guard let k else { continue }
                for j in [k, k + 1] where j < path.segments.count && path.segments[j].followsPointer {
                    let c0 = path.held(j, at: t0).centre
                    let c1 = path.held(j, at: t1).centre
                    centreBound += hypot(c1.x - c0.x, c1.y - c0.y)
                }
            }
            let dWidth = abs(w / b.scale - w / a.scale)
            let dCentre = hypot(b.centre.x - a.centre.x, b.centre.y - a.centre.y)
            #expect(
                dWidth <= widthBound + 1e-9, "width step \(dWidth) > \(widthBound) at \(t0)",
                sourceLocation: sourceLocation)
            #expect(
                dCentre <= centreBound + 1e-9, "centre step \(dCentre) > \(centreBound) at \(t0)",
                sourceLocation: sourceLocation)
        }
    }
}
