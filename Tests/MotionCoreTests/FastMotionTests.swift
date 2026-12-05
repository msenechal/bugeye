import BugeyeCore
import MotionCore
import Testing

@Suite struct FastMotionTests {
    static func intervals(_ b: TimelineBuilder) -> [MediaRange] {
        FastMotion.intervals(PointerPath(timeline: b.file(), area: b.area), areaWidth: b.area.width)
    }

    @Test func aFlickIsOneInterval() {
        var b = TimelineBuilder(area: Size2D(width: 1440, height: 900))
        b.glide(1, 1.2, from: Point2D(x: 100, y: 450), to: Point2D(x: 700, y: 450))  // 3000 pt/s
        let found = Self.intervals(b)
        #expect(found.count == 1)
        // Speed = path over the window ÷ 0.2: the fifth 50 pt step is the first over 1080 pt/s.
        #expect(abs(found[0].start - (1 + 5 / 60.0)) < 1e-3)  // timeline times are whole milliseconds
        #expect(abs(found[0].end - 1.2) < 1e-3)
    }

    @Test func slowMotionIsNotFast() {
        var b = TimelineBuilder()
        b.glide(1, 3, from: Point2D(x: 100, y: 450), to: Point2D(x: 1100, y: 450))  // 500 pt/s
        #expect(Self.intervals(b).isEmpty)
    }

    @Test func theThresholdFollowsTheAreaWidth() {
        // 1200 pt/s: fast on a 1440 pt area (1080), not on a 2560 pt one (1920).
        var narrow = TimelineBuilder(area: Size2D(width: 1440, height: 900))
        narrow.glide(1, 1.5, from: Point2D(x: 100, y: 450), to: Point2D(x: 700, y: 450))
        var wide = TimelineBuilder(area: Size2D(width: 2560, height: 1440))
        wide.glide(1, 1.5, from: Point2D(x: 100, y: 450), to: Point2D(x: 700, y: 450))
        #expect(Self.intervals(narrow).count == 1)
        #expect(Self.intervals(wide).isEmpty)
    }

    @Test func theSpeedReadsTheInterpolatedPathOverTheWindow() {
        // Samples 0.1 s apart at 2000 pt/s: the window holds one whole step and half of the one before.
        var b = TimelineBuilder()
        for i in 0...5 { b.move(1 + Double(i) * 0.1, Double(i) * 200, 0) }
        let path = PointerPath(timeline: b.file(), area: b.area)
        #expect(abs(FastMotion.speed(at: 1.3, path: path) - 2000) < 1e-6)
        // Never before the first sample: at 1.1 the window reaches back only to 1.0.
        #expect(abs(FastMotion.speed(at: 1.1, path: path) - 1000) < 1e-6)
    }

    @Test func flicksCloserThanATenthMerge() {
        var b = TimelineBuilder()
        b.glide(1, 1.2, from: Point2D(x: 100, y: 450), to: Point2D(x: 700, y: 450))
        b.glide(1.25, 1.45, from: Point2D(x: 700, y: 450), to: Point2D(x: 100, y: 450))
        #expect(Self.intervals(b).count == 1)
    }

    @Test func flicksFurtherApartStaySeparate() {
        var b = TimelineBuilder()
        b.glide(1, 1.2, from: Point2D(x: 100, y: 450), to: Point2D(x: 700, y: 450))
        b.glide(2, 2.2, from: Point2D(x: 700, y: 450), to: Point2D(x: 100, y: 450))
        #expect(Self.intervals(b).count == 2)
    }
}

@Suite struct FastMotionAgreementTests {
    /// `intervals` walks the samples; it must read the same speeds as `speed(at:)`.
    @Test func intervalsAgreeWithSpeedOnRandomPaths() {
        for seed in 1...50 {
            var g = SeededGenerator(seed: UInt64(seed))
            var b = TimelineBuilder()
            var t = 0.0
            for _ in 0..<200 {
                t += g.range(0.001, 0.15)
                b.move(t, g.range(0, 1440), g.range(0, 900))
            }
            let path = PointerPath(timeline: b.file(), area: b.area)
            let threshold = ZoomRules.fastSpeed(areaWidth: 1440)
            let fastTimes = path.samples.filter { FastMotion.speed(at: $0.t, path: path) > threshold }.map(\.t)
            let intervals = FastMotion.intervals(path, areaWidth: 1440)
            for time in fastTimes {
                #expect(intervals.contains { $0.start <= time && time <= $0.end }, "seed \(seed) at \(time)")
            }
            for interval in intervals {
                #expect(fastTimes.contains(interval.start) && fastTimes.contains(interval.end), "seed \(seed)")
            }
        }
    }
}
