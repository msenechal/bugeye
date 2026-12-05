import BugeyeCore
import RecordingCore
import Testing

@Suite struct ZoomFrameGeometryTests {
    let area = Size2D(width: 1440, height: 900)

    func segment(scale: Double, focus: Point2D) -> ZoomSegment {
        ZoomSegment(range: MediaRange(start: 0, end: 2), scale: scale, focus: focus, isAutomatic: false)
    }

    @Test func theViewIsTheAreaOverTheScaleAroundTheFocus() {
        let rect = ZoomFrameGeometry.viewRect(of: segment(scale: 2, focus: Point2D(x: 720, y: 450)), area: area)
        #expect(rect == Rect2D(x: 360, y: 225, width: 720, height: 450))
    }

    @Test func theViewStaysInsideTheArea() {
        let corner = ZoomFrameGeometry.viewRect(of: segment(scale: 2, focus: Point2D(x: 10, y: 890)), area: area)
        #expect(corner == Rect2D(x: 0, y: 450, width: 720, height: 450))
        let far = ZoomFrameGeometry.viewRect(of: segment(scale: 2.5, focus: Point2D(x: 1440, y: 0)), area: area)
        #expect(far == Rect2D(x: 864, y: 0, width: 576, height: 360))
    }

    @Test func aBadScaleShowsTheWholeArea() {
        let rect = ZoomFrameGeometry.viewRect(of: segment(scale: 0, focus: Point2D(x: 5, y: 5)), area: area)
        #expect(rect == Rect2D(x: 0, y: 0, width: 1440, height: 900))
    }

    @Test func focusIsClamped() {
        #expect(ZoomFrameGeometry.focus(center: Point2D(x: -5, y: 2000), area: area) == Point2D(x: 720, y: 450))
    }

    /// Final review of #47, M1: a 2× view's centre stays where the view fits.
    @Test func focusIsClampedToTheCentresTheViewCanHave() {
        #expect(
            ZoomFrameGeometry.focus(center: Point2D(x: -5, y: 2000), area: area, scale: 2)
                == Point2D(x: 360, y: 675))
        #expect(
            ZoomFrameGeometry.focus(center: Point2D(x: 500, y: 300), area: area, scale: 2) == Point2D(x: 500, y: 300))
    }

    @Test func aspectFitCentres() {
        let wide = ZoomFrameGeometry.aspectFit(
            Size2D(width: 2880, height: 1800), in: Rect2D(x: 0, y: 0, width: 1000, height: 1000))
        #expect(wide == Rect2D(x: 0, y: 187.5, width: 1000, height: 625))
        let empty = ZoomFrameGeometry.aspectFit(
            Size2D(width: 0, height: 10), in: Rect2D(x: 3, y: 4, width: 10, height: 10))
        #expect(empty.size == Size2D(width: 0, height: 0))
    }
}
