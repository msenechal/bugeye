import BugeyeCore
import MotionCore
import Testing

@Suite struct PointerPathTests {
    @Test func interpolatesBetweenSamplesAndHoldsTheEnds() {
        var b = TimelineBuilder()
        b.move(1, 100, 100)
        b.move(2, 200, 300)
        let path = PointerPath(timeline: b.file(), area: b.area)
        #expect(path.point(at: 0.5) == Point2D(x: 720, y: 450))
        #expect(path.point(at: 1) == Point2D(x: 100, y: 100))
        #expect(path.point(at: 1.5) == Point2D(x: 150, y: 200))
        #expect(path.point(at: 9) == Point2D(x: 200, y: 300))
    }

    @Test func withoutATimelineThePointerIsTheCentre() {
        let path = PointerPath(timeline: nil, area: Size2D(width: 100, height: 60))
        #expect(path.point(at: 3) == Point2D(x: 50, y: 30))
    }

    @Test func downsUpsAndScrollsAreSamplesToo() {
        var b = TimelineBuilder()
        b.click(1, 10, 10)
        b.scroll(2, 30, 30)
        let path = PointerPath(timeline: b.file(), area: b.area)
        #expect(path.samples.map(\.t) == [1, 1.08, 2])
    }

    @Test func theLastSampleAtATimeWins() {
        var b = TimelineBuilder()
        b.move(1, 0, 0)
        b.move(1, 50, 50)
        b.move(2, 150, 50)
        let path = PointerPath(timeline: b.file(), area: b.area)
        #expect(path.point(at: 1.5) == Point2D(x: 100, y: 50))
    }

    @Test func linesOutOfTimeOrderAreSorted() {
        var b = TimelineBuilder()
        b.move(2, 200, 0)
        b.move(1, 100, 0)
        let file = TimelineFile(header: b.file().header, lines: b.lines)
        #expect(PointerPath(timeline: file, area: b.area).point(at: 1.5) == Point2D(x: 150, y: 0))
    }
}

@Suite struct ZoomInputsTests {
    @Test func anchorsAreLeftAndRightDownsInsideTheArea() {
        var b = TimelineBuilder(area: Size2D(width: 1000, height: 800))
        b.click(1, 10, 10)
        b.click(2, 20, 20, button: .right)
        b.click(3, 30, 30, button: .other)
        b.click(4, 1001, 30)
        b.click(5, 1000, 800)
        let inputs = ZoomInputs(timeline: b.file(), area: b.area)
        #expect(inputs.anchors.map(\.t) == [1, 2, 5])
    }

    @Test func anAnchorCarriesItsElementFrame() {
        var b = TimelineBuilder()
        let frame = Rect2D(x: 5, y: 6, width: 70, height: 20)
        b.click(1, 10, 10, element: element("AXButton", "Save", frame: frame))
        b.click(2, 10, 10, status: .none)
        let inputs = ZoomInputs(timeline: b.file(), area: b.area)
        #expect(inputs.anchors.map(\.elementFrame) == [frame, nil])
    }

    @Test func breaksAreFocusAndPauseLines() {
        var b = TimelineBuilder()
        b.pause(1)
        b.resume(1.5)
        b.focus(2, app: "com.apple.Keynote", name: "Keynote")
        b.add(3, .area(Rect2D(x: 0, y: 0, width: 10, height: 10)))
        let inputs = ZoomInputs(timeline: b.file(), area: b.area)
        #expect(inputs.breaks == [1, 2])
    }

    @Test func scrollsAndKeysAreActivity() {
        var b = TimelineBuilder()
        b.scroll(1, 5, 6)
        b.key(2, "S", [.cmd])
        let inputs = ZoomInputs(timeline: b.file(), area: b.area)
        #expect(inputs.scrolls.map(\.t) == [1])
        #expect(inputs.scrolls.map(\.point) == [Point2D(x: 5, y: 6)])
        #expect(inputs.keys == [2])
    }
}
