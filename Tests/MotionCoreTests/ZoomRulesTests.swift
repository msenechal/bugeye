import BugeyeCore
import MotionCore
import Testing

@Suite struct ZoomRulesTests {
    @Test func everyConstantHasTheSpecsValue() {
        #expect(ZoomRules.ease == 0.7)
        #expect(ZoomRules.lead == 0.3)
        #expect(ZoomRules.hold == 1.5)
        #expect(ZoomRules.minimumHold == 1.0)
        #expect(ZoomRules.clusterGap == 2.5)
        #expect(ZoomRules.panGap == 3.0)
        #expect(ZoomRules.followOutside == 0.5)
        #expect(ZoomRules.followTimeConstant == 0.3)
        #expect(ZoomRules.clickPad == 60)
        #expect(ZoomRules.fitMargin == 1.2)
        #expect(ZoomRules.elementMaxFraction == 0.5)
        #expect(ZoomRules.fastWindow == 0.2)
        #expect(ZoomRules.fastMerge == 0.1)
        #expect(ZoomRules.followDeadZone == 0.3)
        #expect(ZoomRules.sampleRate == 60)
        #expect(ZoomRules.breakHoldFloor == 0.3)
        #expect(ZoomRules.addZoomLength == 3)
    }

    @Test func theMinimumScaleIsTheSmallestChoice() {
        let retina = VideoGeometry(
            pixelSize: Size2D(width: 2880, height: 1800), pointSize: Size2D(width: 1440, height: 900), frameRate: 60)
        let oneX = VideoGeometry(
            pixelSize: Size2D(width: 1920, height: 1080), pointSize: Size2D(width: 1920, height: 1080), frameRate: 60)
        #expect(ZoomRules.minimumScale(retina) == 1.5)
        #expect(ZoomRules.minimumScale(oneX) == 1.25)
    }

    @Test func fastSpeedIsAtLeast1000PointsASecond() {
        #expect(ZoomRules.fastSpeed(areaWidth: 1000) == 1000)
        #expect(ZoomRules.fastSpeed(areaWidth: 1440) == 1080)
        #expect(ZoomRules.fastSpeed(areaWidth: 2560) == 1920)
    }

    @Test func easeInOutCubic() {
        #expect(ZoomRules.ease(-1) == 0)
        #expect(ZoomRules.ease(0) == 0)
        #expect(ZoomRules.ease(0.25) == 0.0625)
        #expect(ZoomRules.ease(0.5) == 0.5)
        #expect(ZoomRules.ease(0.75) == 0.9375)
        #expect(ZoomRules.ease(1) == 1)
        #expect(ZoomRules.ease(2) == 1)
    }

    @Test func theEaseOfASegmentIsAtMostAFifthTimesTwoOfItsLength() {
        #expect(ZoomRules.ease(forDuration: 10) == 0.7)
        #expect(ZoomRules.ease(forDuration: 1) == 0.4)
    }
}
