import BugeyeCore
import Foundation
import RecordingCore
import Testing

@Suite struct TimelineLayoutTests {
    @Test func atFitTheWholeSourceSpansTheWidth() {
        let layout = TimelineLayout(duration: 60, width: 600)
        #expect(layout.pointsPerSecond == 10)
        #expect(layout.x(for: 0) == 0)
        #expect(layout.x(for: 60) == 600)
        #expect(layout.time(at: 300) == 30)
        #expect(layout.time(at: -50) == 0)
        #expect(layout.time(at: 900) == 60)
    }

    @Test func zoomedAndScrolled() {
        var layout = TimelineLayout(duration: 60, width: 600, zoom: 2, scroll: 300)
        #expect(layout.contentWidth == 1200)
        #expect(layout.x(for: 30) == 300)
        #expect(layout.time(at: 0) == 15)
        layout.scroll = 5000
        #expect(layout.clamped().scroll == 600)
        layout.scroll = -10
        #expect(layout.clamped().scroll == 0)
    }

    @Test func viewZoomStepsByOneAndAHalfAndFits() {
        let layout = TimelineLayout(duration: 60, width: 600)
        let zoomedIn = layout.zoomedIn()
        #expect(zoomedIn.zoom == 1.5)
        #expect(zoomedIn.zoomedIn().zoom == 2.25)
        #expect(zoomedIn.zoomedOut().zoom == 1)
        #expect(layout.zoomedOut().zoom == 1)
        let fit = TimelineLayout(duration: 60, width: 600, zoom: 3, scroll: 400).fitted()
        #expect(fit.zoom == 1 && fit.scroll == 0)
    }

    @Test func zoomInStopsAtTheMaximum() {
        var layout = TimelineLayout(duration: 60, width: 600)
        for _ in 0..<40 { layout = layout.zoomedIn() }
        #expect(layout.zoom == TimelineLayout.maximumZoom)
    }

    @Test func zoomKeepsTheAnchorTimeUnderTheSameX() {
        let layout = TimelineLayout(duration: 60, width: 600)
        let zoomed = layout.zoomedIn(anchor: 20)
        #expect(abs(zoomed.x(for: 20) - layout.x(for: 20)) < 1e-9)
    }

    @Test(arguments: [
        (60.0, 600.0, 10.0), (60, 6000, 1), (60, 3600, 1), (60, 3599, 5), (3600, 600, 600), (7200, 600, 1800),
        (36000, 600, 3600),
    ])
    func tickStepIsTheSmallestLeavingSixtyPoints(duration: Double, width: Double, step: Double) {
        #expect(TimelineLayout(duration: duration, width: width).tickStep == step)
    }

    @Test func ticksCoverTheVisibleRange() {
        let layout = TimelineLayout(duration: 60, width: 600)
        #expect(layout.ticks() == [0, 10, 20, 30, 40, 50, 60])
        let scrolled = TimelineLayout(duration: 60, width: 600, zoom: 2, scroll: 300)
        #expect(scrolled.ticks() == [15, 20, 25, 30, 35, 40, 45])
    }

    @Test func hitTestingFindsEdgesWithinSixPointsAndBodiesBetween() {
        let layout = TimelineLayout(duration: 60, width: 600)
        let a = UUID()
        let blocks = [(id: a, range: MediaRange(start: 10, end: 20))]
        #expect(layout.hitTest(x: 96, blocks: blocks) == .edge(a, .start))
        #expect(layout.hitTest(x: 105, blocks: blocks) == .edge(a, .start))
        #expect(layout.hitTest(x: 150, blocks: blocks) == .body(a))
        #expect(layout.hitTest(x: 197, blocks: blocks) == .edge(a, .end))
        #expect(layout.hitTest(x: 206, blocks: blocks) == .edge(a, .end))
        #expect(layout.hitTest(x: 207, blocks: blocks) == nil)
        #expect(layout.hitTest(x: 93, blocks: blocks) == nil)
    }

    @Test func touchingBlocksResolveToTheOneUnderThePointer() {
        let layout = TimelineLayout(duration: 60, width: 600)
        let a = UUID()
        let b = UUID()
        let blocks = [(id: a, range: MediaRange(start: 10, end: 20)), (id: b, range: MediaRange(start: 20, end: 30))]
        #expect(layout.hitTest(x: 198, blocks: blocks) == .edge(a, .end))
        #expect(layout.hitTest(x: 202, blocks: blocks) == .edge(b, .start))
        #expect(layout.hitTest(x: 200, blocks: blocks) == .edge(b, .start))
    }

    @Test func aNarrowBlockKeepsItsMiddleThirdAsBody() {
        let layout = TimelineLayout(duration: 60, width: 600)
        let a = UUID()
        let blocks = [(id: a, range: MediaRange(start: 10, end: 11.2))]
        #expect(layout.hitTest(x: 106, blocks: blocks) == .body(a))
        #expect(layout.hitTest(x: 101, blocks: blocks) == .edge(a, .start))
        #expect(layout.hitTest(x: 111, blocks: blocks) == .edge(a, .end))
    }

    @Test func snappingPullsWithinSixPoints() {
        let layout = TimelineLayout(duration: 60, width: 600)
        #expect(layout.snap(10.5, to: [11, 30]) == 11)
        #expect(layout.snap(10.3, to: [11, 30]) == 10.3)
        #expect(layout.snap(10.5, to: [10.9, 10.2]) == 10.2)
        #expect(layout.snap(10.5, to: []) == 10.5)
    }

    @Test func playheadDoesNotTrapWithAnEmptySource() {
        let layout = TimelineLayout(duration: 0, width: 600)
        #expect(layout.pointsPerSecond == 0)
        #expect(layout.time(at: 100) == 0)
        #expect(layout.tickStep == 1)
        #expect(layout.ticks() == [0])
    }

    @Test func filmstripFramesAreEightyPointsApart() {
        let layout = TimelineLayout(duration: 60, width: 600)
        #expect(layout.filmstripTimes() == [0, 8, 16, 24, 32, 40, 48, 56])
    }
}

@Suite struct TimelineWindowLayoutTests {
    @Test func fixedHeightsAreTheSpecs() {
        typealias W = TimelineWindowLayout
        #expect(W.transportHeight == 40)
        #expect(W.rulerHeight == 20)
        #expect(W.videoLaneHeight == 52)
        #expect(W.zoomLaneHeight == 28)
        #expect(W.captionsLaneHeight == 36)
        #expect(W.statusHeight == 18)
        #expect(W.inspectorHeight == 64)
        #expect(W.labelColumnWidth == 64)
        #expect(W.defaultSize == Size2D(width: 1080, height: 720))
        #expect(W.minimumSize == Size2D(width: 760, height: 560))
    }

    @Test func atTheMinimumSizeNothingIsNegative() {
        let layout = TimelineWindowLayout(contentSize: TimelineWindowLayout.minimumSize)
        #expect(layout.previewHeight > 0)
        #expect(layout.lanesWidth > 0)
        #expect(layout.previewHeight + TimelineWindowLayout.fixedHeight == 560)
    }

    @Test func belowTheMinimumTheHeightsStayNonNegative() {
        let layout = TimelineWindowLayout(contentSize: Size2D(width: 10, height: 10))
        #expect(layout.previewHeight == 0)
        #expect(layout.lanesWidth == 0)
    }
}
