import BugeyeCore
import Foundation
import MotionCore
import Testing

/// The plan on the spec §6 fixtures: their stated outcomes, golden plans, and the §5.1 properties.
@Suite struct ZoomPlanTests {
    static func plan(_ f: ZoomFixture) -> [ZoomSegment] {
        ZoomPlanner.plan(timeline: f.timeline, geometry: f.geometry, duration: f.duration)
    }

    // MARK: Stated outcomes

    @Test func aClickBurstIsOne2xSegment() {
        let plan = Self.plan(ZoomFixtures.clickBurst())
        #expect(plan.count == 1)
        #expect(plan.first?.scale == 2)
        #expect(plan.first?.isAutomatic == true)
    }

    @Test func twoCornersAreTwoSegmentsJoinedByAPan() {
        let plan = Self.plan(ZoomFixtures.twoCorners())
        #expect(plan.count == 2)
        guard plan.count == 2 else { return }
        #expect(plan[1].range.start - plan[0].range.end <= ZoomRules.panGap)
        #expect(plan[0].focus.x < 720 && plan[1].focus.x > 720)
    }

    @Test func farApartClicksReturnTo1xBetween() {
        let plan = Self.plan(ZoomFixtures.farApart())
        #expect(plan.count == 2)
        guard plan.count == 2 else { return }
        #expect(plan[1].range.start - plan[0].range.end > ZoomRules.panGap)
    }

    @Test func aFlickBeforeTheClickDelaysTheZoomUntilAfterIt() {
        let f = ZoomFixtures.fastFlick()
        let inputs = ZoomInputs(timeline: f.timeline, area: f.builder.area)
        let fast = FastMotion.intervals(inputs.pointer, areaWidth: f.builder.area.width)
        let plan = Self.plan(f)
        #expect(plan.count == 1)
        #expect(!fast.isEmpty)
        #expect(plan.first.map { $0.range.start >= fast.last!.end } == true)
    }

    @Test func aWideElementsFrameIsIgnored() {
        let plan = Self.plan(ZoomFixtures.wideElement())
        #expect(plan.count == 1)
        #expect(plan.first?.scale == 2)
        #expect(plan.first?.focus == Point2D(x: 700, y: 400))
    }

    @Test func scrollingInsideExtendsTheHold() {
        let plan = Self.plan(ZoomFixtures.scrollRead())
        // the last scroll is at 8; hold 1.5; ease 0.7
        #expect(plan.count == 1)
        #expect(plan.first.map { abs($0.range.end - 10.2) < 1e-9 } == true)
    }

    @Test func anAppSwitchEndsTheZoom() {
        let plan = Self.plan(ZoomFixtures.appSwitch())
        #expect(plan.count == 1)
        #expect(plan.first.map { abs($0.range.end - 4.7) < 1e-9 } == true)
    }

    @Test func retinaAnd1xGiveTheSameRangesAtTheirOwnScales() {
        let retina = Self.plan(ZoomFixtures.clickBurst())
        let oneX = Self.plan(ZoomFixtures.clickBurst(scale: 1))
        #expect(retina.map(\.range) == oneX.map(\.range))
        #expect(retina.map(\.scale) == [2])
        #expect(oneX.map(\.scale) == [1.5])
    }

    @Test func areaLinesDoNotChangeTheWindowRecordingsPlan() {
        let f = ZoomFixtures.windowRecording()
        var plain = f.builder
        plain.lines.removeAll {
            if case .area = $0.event { return true }
            return false
        }
        let without = ZoomPlanner.plan(timeline: plain.file(kind: .window), geometry: f.geometry, duration: f.duration)
        #expect(Self.plan(f).map(GoldenSegment.init) == without.map(GoldenSegment.init))
        #expect(Self.plan(f).count == 1)
    }

    @Test func aPauseCutsTheZoom() {
        let plan = Self.plan(ZoomFixtures.pauseCut())
        #expect(plan.count == 1)
        #expect(plan.first.map { abs($0.range.end - 4.2) < 1e-9 } == true)
    }

    @Test func aFocusLineJustAfterTheOnlyClickMakesNoSegment() {
        #expect(Self.plan(ZoomFixtures.breakAfterClick()).isEmpty)
    }

    @Test func aFocusLineBeforeAClickStartsTheSegment() {
        #expect(Self.plan(ZoomFixtures.breakBeforeClick()).first?.range.start == 1.5)
    }

    @Test func aTimelineWithoutClicksHasNoPlan() {
        var b = TimelineBuilder()
        b.glide(0, 5, from: Point2D(x: 0, y: 0), to: Point2D(x: 500, y: 500))
        b.scroll(2, 250, 250)
        #expect(ZoomPlanner.plan(timeline: b.file(), geometry: b.geometry, duration: 10).isEmpty)
    }

    @Test func anEmptyAreaHasNoPlan() {
        var b = TimelineBuilder()
        b.click(1, 0, 0)
        let empty = VideoGeometry(
            pixelSize: Size2D(width: 0, height: 0), pointSize: Size2D(width: 0, height: 0), frameRate: 60)
        #expect(ZoomPlanner.plan(timeline: b.file(), geometry: empty, duration: 10).isEmpty)
    }

    @Test func everySegmentHasANewId() {
        let plan = Self.plan(ZoomFixtures.twoCorners())
        #expect(Set(plan.map(\.id)).count == plan.count)
        #expect(Self.plan(ZoomFixtures.twoCorners()).map(\.id) != plan.map(\.id))
    }

    // MARK: Goldens

    @Test(arguments: ZoomFixtures.named.map(\.name))
    func theGoldenPlan(_ name: String) throws {
        let fixture = try #require(ZoomFixtures.named.first { $0.name == name })
        let plan = Self.plan(fixture).map(GoldenSegment.init)
        let path = "plans/\(name).json"
        if Goldens.recording {
            try Goldens.write(try Goldens.encoder().encode(plan) + Data("\n".utf8), path)
            return
        }
        let golden = try JSONDecoder().decode([GoldenSegment].self, from: Goldens.read(path))
        #expect(golden.count == plan.count, "golden \(name): \(plan)")
        for (a, b) in zip(golden, plan) { #expect(a.isClose(to: b), "golden \(name): \(b) vs \(a)") }
    }

    // MARK: Properties

    @Test(arguments: ZoomFixtures.named.map(\.name))
    func thePropertiesHoldOnTheFixture(_ name: String) throws {
        let fixture = try #require(ZoomFixtures.named.first { $0.name == name })
        ZoomProperties.check(fixture)
    }

    @Test func thePropertiesHoldOn500SeededTimelines() {
        for seed in 1...500 {
            var g = SeededGenerator(seed: UInt64(seed) &* 7919)
            let f = ZoomFixtures.randomDemo(seed: UInt64(seed), minutes: g.range(0.3, 2), name: "random \(seed)")
            ZoomProperties.check(f)
        }
    }

    @Test func aOneHourTimelinePlansInUnderASecond() {
        var b = TimelineBuilder()
        var g = SeededGenerator(seed: 42)
        var p = Point2D(x: 720, y: 450)
        for i in 0..<(3600 * 30) {
            p = Point2D(x: min(max(p.x + g.range(-8, 8), 0), 1440), y: min(max(p.y + g.range(-8, 8), 0), 900))
            b.add(Double(i) / 30, .move(p))
            // A click every 1.8 s, where the pointer is: 2000 in the hour.
            if i % 54 == 15 { b.add(Double(i) / 30, .down(id: i, button: .left, at: p, clicks: 1)) }
        }
        let timeline = b.file()
        let clock = ContinuousClock()
        var plan: [ZoomSegment] = []
        let elapsed = clock.measure {
            plan = ZoomPlanner.plan(timeline: timeline, geometry: b.geometry, duration: 3600)
        }
        #expect(!plan.isEmpty)
        #expect(elapsed < .seconds(1), "took \(elapsed)")
    }
}

/// The §5.1 properties.
enum ZoomProperties {
    static func check(_ f: ZoomFixture, sourceLocation: SourceLocation = #_sourceLocation) {
        let geometry = f.geometry
        let area = f.builder.area
        let timeline = f.timeline
        let plan = ZoomPlanner.plan(timeline: timeline, geometry: geometry, duration: f.duration)
        let inputs = ZoomInputs(timeline: timeline, area: area)
        let fast = FastMotion.intervals(inputs.pointer, areaWidth: area.width)
        let tag = f.name
        for (i, s) in plan.enumerated() {
            #expect(
                s.range.start >= 0 && s.range.end <= f.duration, "\(tag): \(s.range) outside",
                sourceLocation: sourceLocation)
            #expect(
                s.range.duration >= ZoomSegment.minimumDuration - 1e-9, "\(tag): short", sourceLocation: sourceLocation)
            #expect(
                geometry.zoomChoices.contains(s.scale) && s.scale <= geometry.defaultZoom, "\(tag): scale",
                sourceLocation: sourceLocation)
            #expect(s.isAutomatic, sourceLocation: sourceLocation)
            let view = ZoomPlanner.viewport(scale: s.scale, focus: s.focus, area: area)
            #expect(
                view.minX >= -1e-9 && view.minY >= -1e-9 && view.maxX <= area.width + 1e-9
                    && view.maxY <= area.height + 1e-9, "\(tag): viewport \(view)", sourceLocation: sourceLocation)
            if i > 0 {
                #expect(plan[i - 1].range.end <= s.range.start, "\(tag): overlap", sourceLocation: sourceLocation)
            }
            // A zoom in from 1×: no fast motion during its ease.
            let isZoomIn = i == 0 || s.range.start - plan[i - 1].range.end > ZoomRules.panGap
            if isZoomIn {
                let e = ZoomRules.ease(forDuration: s.range.duration)
                for interval in fast where interval.start < s.range.start + e && interval.end > s.range.start {
                    Issue.record("\(tag): ease of \(s.range) overlaps fast \(interval)", sourceLocation: sourceLocation)
                }
                // At most one zoom-in from 1× starts in any 3 s window.
                let others = plan.enumerated().filter { j, o in
                    j != i && (j == 0 || o.range.start - plan[j - 1].range.end > ZoomRules.panGap)
                        && abs(o.range.start - s.range.start) < 3
                }
                #expect(others.isEmpty, "\(tag): two zoom-ins within 3 s", sourceLocation: sourceLocation)
            }
            for line in inputs.breaks
            where line > s.range.start && line < s.range.end - (ZoomRules.ease + ZoomRules.breakHoldFloor) - 1e-9 {
                Issue.record("\(tag): \(s.range) spans a break at \(line)", sourceLocation: sourceLocation)
            }
        }
        let again = ZoomPlanner.plan(timeline: timeline, geometry: geometry, duration: f.duration)
        #expect(
            again.map(GoldenSegment.init) == plan.map(GoldenSegment.init), "\(tag): not deterministic",
            sourceLocation: sourceLocation)
    }
}
