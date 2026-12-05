import BugeyeCore
import Foundation
import MotionCore
import Testing

/// One test per step of spec §5.1.
@Suite struct ZoomPlannerStepTests {
    static let area = Size2D(width: 1440, height: 900)
    static let retina = VideoGeometry(
        pixelSize: Size2D(width: 2880, height: 1800), pointSize: area, frameRate: 60)

    static func anchor(_ t: Double, _ x: Double, _ y: Double, frame: Rect2D? = nil) -> ZoomInputs.Anchor {
        ZoomInputs.Anchor(t: t, point: Point2D(x: x, y: y), elementFrame: frame)
    }

    // Step 2

    @Test func anAnchorBoxIsA120PointSquare() {
        #expect(
            ZoomPlanner.anchorBox(Self.anchor(1, 500, 400), area: Self.area)
                == Rect2D(x: 440, y: 340, width: 120, height: 120))
    }

    @Test func aSmallElementFrameJoinsTheBox() {
        let frame = Rect2D(x: 400, y: 380, width: 300, height: 40)
        #expect(
            ZoomPlanner.anchorBox(Self.anchor(1, 500, 400, frame: frame), area: Self.area)
                == Rect2D(x: 400, y: 340, width: 300, height: 120))
    }

    @Test func aFrameOverHalfTheAreaIsIgnored() {
        let wide = Rect2D(x: 100, y: 50, width: 1200, height: 800)
        let tall = Rect2D(x: 450, y: 0, width: 100, height: 451)
        for frame in [wide, tall] {
            #expect(
                ZoomPlanner.anchorBox(Self.anchor(1, 500, 400, frame: frame), area: Self.area)
                    == Rect2D(x: 440, y: 340, width: 120, height: 120))
        }
    }

    @Test func aFrameOutsideTheAreaIsIgnoredAndOnePartlyInsideIsClipped() {
        let outside = Rect2D(x: 1500, y: 0, width: 100, height: 40)
        #expect(
            ZoomPlanner.anchorBox(Self.anchor(1, 500, 400, frame: outside), area: Self.area)
                == Rect2D(x: 440, y: 340, width: 120, height: 120))
        let edge = Rect2D(x: 1400, y: 10, width: 100, height: 40)
        #expect(
            ZoomPlanner.anchorBox(Self.anchor(1, 1380, 30, frame: edge), area: Self.area)
                == Rect2D(x: 1320, y: 0, width: 120, height: 90))
    }

    @Test func aCornerClicksBoxIsClippedToTheArea() {
        #expect(
            ZoomPlanner.anchorBox(Self.anchor(1, 0, 0), area: Self.area) == Rect2D(x: 0, y: 0, width: 60, height: 60))
    }

    @Test func fitScaleLeavesAMargin() {
        let box = Rect2D(x: 0, y: 0, width: 300, height: 100)
        #expect(ZoomPlanner.fitScale(box, area: Self.area) == 4)  // min(1440 / 360, 900 / 120)
        #expect(ZoomPlanner.fitScale(Rect2D(x: 0, y: 0, width: 0, height: 0), area: Self.area) == .infinity)
    }

    // Step 3

    static func inputs(_ b: TimelineBuilder) -> ZoomInputs { ZoomInputs(timeline: b.file(), area: b.area) }

    static func clusters(_ b: TimelineBuilder) -> [ZoomPlanner.Cluster] {
        let inputs = inputs(b)
        return ZoomPlanner.clusters(
            inputs, fast: FastMotion.intervals(inputs.pointer, areaWidth: b.area.width), geometry: b.geometry)
    }

    @Test func clicksWithinTheGapCluster() {
        var b = TimelineBuilder()
        b.click(1, 500, 400)
        b.click(3.5, 520, 400)
        b.click(6.1, 540, 400)
        let found = Self.clusters(b)
        #expect(found.map { $0.anchors.map(\.t) } == [[1, 3.5], [6.1]])
    }

    @Test func aBreakBetweenClicksSplits() {
        var b = TimelineBuilder()
        b.click(1, 500, 400)
        b.focus(1.5, app: "a", name: "A")
        b.click(2, 520, 400)
        #expect(Self.clusters(b).count == 2)
    }

    @Test func fastMotionBetweenClicksSplits() {
        var b = TimelineBuilder()
        b.click(1, 500, 400)
        b.glide(1.4, 1.7, from: Point2D(x: 500, y: 400), to: Point2D(x: 1400, y: 400))
        b.glide(1.8, 2.1, from: Point2D(x: 1400, y: 400), to: Point2D(x: 520, y: 400))
        b.click(2.5, 520, 400)
        #expect(Self.clusters(b).count == 2)
    }

    @Test func aFlickEndingOnTheFirstClickDoesNotSplit() {
        // P5: the fast interval that began before the first click is the flick's trailing read.
        var b = TimelineBuilder()
        b.glide(0.7, 1, from: Point2D(x: 1400, y: 400), to: Point2D(x: 500, y: 400))
        b.click(1, 500, 400)
        b.click(1.15, 500, 400)
        b.click(2, 520, 400)
        #expect(Self.clusters(b).count == 1)
    }

    @Test func clicksTooFarApartToFitSplit() {
        var b = TimelineBuilder()
        b.click(1, 100, 100)
        b.click(2, 1340, 800)
        #expect(Self.clusters(b).count == 2)
    }

    @Test func aScrollInsideTheViewportExtendsTheActivity() {
        var b = TimelineBuilder()
        b.click(1, 700, 300)
        b.scroll(3, 700, 400)
        b.scroll(5, 700, 400)
        b.click(7, 720, 300)
        let found = Self.clusters(b)
        #expect(found.count == 1)
        #expect(found[0].lastActivity == 7)
    }

    @Test func aScrollOutsideTheViewportDoesNot() {
        var b = TimelineBuilder()
        b.click(1, 300, 300)
        b.scroll(3, 1300, 800)
        let found = Self.clusters(b)
        #expect(found[0].lastActivity == 1)
    }

    @Test func aShortcutExtendsTheActivityButNeverStartsACluster() {
        var b = TimelineBuilder()
        b.key(0.5, "S", [.cmd])
        b.click(1, 700, 300)
        b.key(3, "S", [.cmd])
        b.key(7, "S", [.cmd])
        let found = Self.clusters(b)
        #expect(found.count == 1)
        #expect(found[0].lastActivity == 3)
    }

    // Step 4

    @Test func theScaleIsTheLargestChoiceThatFitsUpToTheDefault() {
        let small = Rect2D(x: 600, y: 300, width: 120, height: 120)
        #expect(ZoomPlanner.scaleAndFocus(small, geometry: Self.retina)?.scale == 2)
        let medium = Rect2D(x: 300, y: 300, width: 500, height: 120)  // fit 2.4
        #expect(ZoomPlanner.scaleAndFocus(medium, geometry: Self.retina)?.scale == 2)
        let large = Rect2D(x: 100, y: 100, width: 700, height: 120)  // fit 1.71
        #expect(ZoomPlanner.scaleAndFocus(large, geometry: Self.retina)?.scale == 1.5)
        let huge = Rect2D(x: 100, y: 100, width: 900, height: 120)  // fit 1.33
        #expect(ZoomPlanner.scaleAndFocus(huge, geometry: Self.retina) == nil)
    }

    @Test func theFocusIsMovedSoTheViewportStaysInside() {
        let corner = Rect2D(x: 0, y: 0, width: 60, height: 60)
        let found = ZoomPlanner.scaleAndFocus(corner, geometry: Self.retina)
        #expect(found?.focus == Point2D(x: 360, y: 225))
    }

    // Step 5

    static func range(_ b: TimelineBuilder, duration: Double = 60) -> MediaRange? {
        let inputs = inputs(b)
        let fast = FastMotion.intervals(inputs.pointer, areaWidth: b.area.width)
        let cluster = ZoomPlanner.clusters(inputs, fast: fast, geometry: b.geometry)[0]
        let (scale, focus) = ZoomPlanner.scaleAndFocus(cluster.box, geometry: b.geometry)!
        return ZoomPlanner.range(
            cluster, scale: scale, focus: focus, inputs: inputs, fast: fast, duration: duration)
    }

    static func close(_ a: MediaRange?, _ start: Double, _ end: Double) -> Bool {
        guard let a else { return false }
        return abs(a.start - start) < 1e-9 && abs(a.end - end) < 1e-9
    }

    @Test func aSingleClicksRange() {
        var b = TimelineBuilder()
        b.click(5, 700, 300)
        // start 5 − 0.3 − 0.7; hold to 5 + 1.5, forced to start + 0.7 + 1 = 5.7; end + 0.7
        #expect(Self.close(Self.range(b), 4, 7.2))
    }

    @Test func theRangeIsClampedToTheSource() {
        var b = TimelineBuilder()
        b.click(0.5, 700, 300)
        #expect(Self.close(Self.range(b, duration: 2.5), 0, 2.5))
        #expect(Self.range(b, duration: 0.9) == nil)
    }

    @Test func fastMotionBeforeTheClickDelaysTheStart() {
        var b = TimelineBuilder()
        b.glide(4, 4.6, from: Point2D(x: 1400, y: 300), to: Point2D(x: 700, y: 300))
        b.move(4.8, 700, 300)
        b.click(5, 700, 300)
        let inputs = Self.inputs(b)
        let fast = FastMotion.intervals(inputs.pointer, areaWidth: b.area.width)
        let found = Self.range(b)!
        #expect(fast.count == 1)
        #expect(found.start >= fast[0].end)
        #expect(found.start < 5)
    }

    @Test func fastMotionThroughTheClickDelaysTheStartPastIt() {
        // P4: the click ends a flick, so its trailing read runs past the click; the ease starts after it.
        var b = TimelineBuilder()
        b.glide(4.7, 5, from: Point2D(x: 1400, y: 300), to: Point2D(x: 700, y: 300))
        b.click(5, 700, 300)
        let inputs = Self.inputs(b)
        let fast = FastMotion.intervals(inputs.pointer, areaWidth: b.area.width)
        let found = Self.range(b)!
        #expect(fast.last!.end > 5)
        #expect(abs(found.start - fast.last!.end) < 1e-9)
    }

    @Test func aBreakBeforeTheClickMovesTheStart() {
        var b = TimelineBuilder()
        b.focus(4.5, app: "a", name: "A")
        b.click(5, 700, 300)
        #expect(Self.range(b)?.start == 4.5)
    }

    @Test func aBreakJustAfterTheClickDropsIt() {
        var b = TimelineBuilder()
        b.click(5, 700, 300)
        b.focus(5.3, app: "a", name: "A")
        #expect(Self.range(b) == nil)
    }

    @Test func aBreakAfterTheMinimumHoldCutsTheHold() {
        var b = TimelineBuilder()
        b.click(5, 700, 300)
        b.scroll(6, 700, 300)
        b.pause(6.2)
        // hold would run to 7.5; cut at 6.2 (≥ 4 + 1.7); end 6.9
        #expect(Self.close(Self.range(b), 4, 6.9))
    }

    @Test func aFlickLeavingTheViewportCutsTheHold() {
        var b = TimelineBuilder()
        b.click(5, 700, 300)
        b.scroll(6.5, 700, 300)
        b.glide(7, 7.3, from: Point2D(x: 700, y: 300), to: Point2D(x: 1400, y: 850))
        let inputs = Self.inputs(b)
        let fast = FastMotion.intervals(inputs.pointer, areaWidth: b.area.width)
        // hold would run to 8.0; cut at the flick's start
        #expect(Self.close(Self.range(b), 4, fast[0].start + 0.7))
    }

    @Test func aFlickInsideTheViewportDoesNotCutTheHold() {
        var b = TimelineBuilder()
        b.click(5, 700, 300)
        b.scroll(6.5, 700, 300)
        b.glide(7, 7.1, from: Point2D(x: 500, y: 300), to: Point2D(x: 900, y: 300))
        #expect(Self.close(Self.range(b), 4, 8.7))
    }

    // Step 6

    @Test func aPointerOutsideTheViewportForHalfASecondMakesItFollow() {
        let viewport = (scale: 2.0, focus: Point2D(x: 360, y: 225))
        var stays = TimelineBuilder()
        stays.click(1, 360, 225)
        var leaves = TimelineBuilder()
        leaves.click(1, 360, 225)
        leaves.glide(2, 4, from: Point2D(x: 360, y: 225), to: Point2D(x: 1000, y: 225))
        let range = MediaRange(start: 0, end: 6)
        for (b, expected) in [(stays, false), (leaves, true)] {
            let inputs = Self.inputs(b)
            #expect(
                ZoomPlanner.follows(
                    range, scale: viewport.scale, focus: viewport.focus, pointer: inputs.pointer, fast: [],
                    area: b.area) == expected)
        }
    }

    @Test func timeDuringFastMotionDoesNotCountTowardFollowing() {
        var b = TimelineBuilder()
        b.click(1, 360, 225)
        b.move(2, 1000, 225)
        b.move(5, 360, 225)
        let inputs = Self.inputs(b)
        #expect(
            !ZoomPlanner.follows(
                MediaRange(start: 0, end: 6), scale: 2, focus: Point2D(x: 360, y: 225), pointer: inputs.pointer,
                fast: [MediaRange(start: 1.5, end: 5)], area: b.area))
    }
}

/// Final review I1–I3 (PR #40).
@Suite struct ZoomPlannerReviewTests {
    @Test func aBreakJustAfterAClickThatEndsAFlickDropsIt() {
        // I1: the flick moves start past the click; the focus line 50 ms later must still drop the cluster (Z17).
        var b = TimelineBuilder()
        b.glide(4.7, 5, from: Point2D(x: 1400, y: 300), to: Point2D(x: 700, y: 300))
        b.click(5, 700, 300)
        b.focus(5.05, app: "a", name: "A")
        #expect(ZoomPlanner.plan(timeline: b.file(), geometry: b.geometry, duration: 20).isEmpty)
    }

    @Test func aBreakAtTheClicksOwnTimeDropsIt() {
        // I2: a break at the first anchor counts as after it (P5).
        var b = TimelineBuilder()
        b.click(5, 700, 300)
        b.focus(5, app: "a", name: "A")
        #expect(ZoomPlanner.plan(timeline: b.file(), geometry: b.geometry, duration: 20).isEmpty)
        var two = TimelineBuilder()
        two.click(5, 700, 300)
        two.pause(5)
        two.click(6, 720, 300)
        #expect(ZoomPlanner.plan(timeline: two.file(), geometry: two.geometry, duration: 20).isEmpty)
    }

    @Test func anEmptyPointSizeMakesNoPlanAndNoAddedZoom() {
        // I3: the contract fills pointSize; without it there is nothing to plan in (P8 revised).
        var b = TimelineBuilder()
        b.click(5, 700, 300)
        let geometry = VideoGeometry(
            pixelSize: Size2D(width: 2880, height: 1800), pointSize: Size2D(width: 0, height: 0), frameRate: 60)
        #expect(ZoomPlanner.plan(timeline: b.file(), geometry: geometry, duration: 20).isEmpty)
        let edit = RecordingEdit(capture: CaptureID(), duration: 20, geometry: geometry)
        #expect(ZoomPlanner.addZoom(at: 1, in: edit, timeline: b.file()) == nil)
    }

    @Test func addZoomWithANonFiniteDurationIsNil() {
        var edit = AddZoomTests.edit()
        edit.duration = .nan
        #expect(ZoomPlanner.addZoom(at: 1, in: edit, timeline: nil) == nil)
    }
}
