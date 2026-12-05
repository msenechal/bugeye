import BugeyeCore
import Foundation
import MotionCore
import Testing

/// Spec §5.4.
@Suite struct AddZoomTests {
    static let geometry = VideoGeometry(
        pixelSize: Size2D(width: 2880, height: 1800), pointSize: Size2D(width: 1440, height: 900), frameRate: 60)

    static func edit(_ segments: [ZoomSegment] = [], duration: Double = 20) -> RecordingEdit {
        var edit = RecordingEdit(capture: CaptureID(), duration: duration, geometry: geometry)
        edit.zoom = segments
        return edit
    }

    static func segment(_ start: Double, _ end: Double) -> ZoomSegment {
        ZoomSegment(
            range: MediaRange(start: start, end: end), scale: 2, focus: Point2D(x: 720, y: 450), isAutomatic: true)
    }

    @Test func aThreeSecondManualSegmentAtTheDefaultZoom() throws {
        var b = TimelineBuilder()
        b.move(0, 900, 500)
        let added = try #require(ZoomPlanner.addZoom(at: 4, in: Self.edit(), timeline: b.file()))
        #expect(added.range == MediaRange(start: 4, end: 7))
        #expect(added.scale == 2)
        #expect(added.focus == Point2D(x: 900, y: 500))
        #expect(!added.isAutomatic)
        #expect(!added.followsPointer)
    }

    @Test func theFocusIsThePointerAnEaseLater() throws {
        var b = TimelineBuilder()
        b.move(4, 400, 300)
        b.move(5, 600, 300)
        let added = try #require(ZoomPlanner.addZoom(at: 4, in: Self.edit(), timeline: b.file()))
        #expect(abs(added.focus.x - 540) < 1e-9)
    }

    @Test func insideASegmentThereIsNone() {
        #expect(ZoomPlanner.addZoom(at: 5, in: Self.edit([Self.segment(4, 8)]), timeline: nil) == nil)
        #expect(ZoomPlanner.addZoom(at: 4, in: Self.edit([Self.segment(4, 8)]), timeline: nil) == nil)
    }

    @Test func nextToASegmentItEndsAtItsStart() {
        let added = ZoomPlanner.addZoom(at: 2, in: Self.edit([Self.segment(4, 8)]), timeline: nil)
        #expect(added?.range == MediaRange(start: 2, end: 4))
        #expect(ZoomPlanner.addZoom(at: 3.5, in: Self.edit([Self.segment(4, 8)]), timeline: nil) == nil)
        // At a segment's end, the space after it is free.
        #expect(ZoomPlanner.addZoom(at: 8, in: Self.edit([Self.segment(4, 8)]), timeline: nil)?.range.end == 11)
    }

    @Test func nearTheEndItIsShortenedOrNone() {
        #expect(ZoomPlanner.addZoom(at: 18, in: Self.edit(), timeline: nil)?.range == MediaRange(start: 18, end: 20))
        #expect(ZoomPlanner.addZoom(at: 19.5, in: Self.edit(), timeline: nil) == nil)
    }

    @Test func withoutATimelineItCentresOnTheArea() {
        #expect(ZoomPlanner.addZoom(at: 1, in: Self.edit(), timeline: nil)?.focus == Point2D(x: 720, y: 450))
    }

    @Test func theFocusIsMovedSoTheViewportStaysInside() {
        var b = TimelineBuilder()
        b.move(0, 10, 890)
        #expect(ZoomPlanner.addZoom(at: 1, in: Self.edit(), timeline: b.file())?.focus == Point2D(x: 360, y: 675))
    }

    @Test func aOneXSourceZoomsTo1point5() {
        var edit = Self.edit()
        edit.geometry = VideoGeometry(
            pixelSize: Size2D(width: 1920, height: 1080), pointSize: Size2D(width: 1920, height: 1080), frameRate: 60)
        #expect(ZoomPlanner.addZoom(at: 1, in: edit, timeline: nil)?.scale == 1.5)
    }
}
