import RecordingCore
import Testing

@Suite struct TimelineTimeTests {
    @Test(arguments: [
        (0.0, "0:00.0"), (12.49, "0:12.4"), (12.4, "0:12.4"), (90, "1:30.0"), (599.99, "9:59.9"),
        (3599.95, "59:59.9"), (3600, "1:00:00.0"), (3725.36, "1:02:05.3"), (2.3, "0:02.3"),
    ])
    func textTruncatesToTenths(seconds: Double, expected: String) {
        #expect(TimelineTime.text(seconds: seconds) == expected)
    }

    @Test(arguments: [Double.nan, -1, -.infinity, .infinity])
    func textOfANonFiniteOrNegativeValueIsZero(seconds: Double) {
        #expect(TimelineTime.text(seconds: seconds) == "0:00.0")
    }

    @Test func aHugeValueDoesNotTrap() {
        #expect(TimelineTime.text(seconds: 1e300).hasSuffix(".0"))
    }

    @Test(arguments: [(0.0, "0:00"), (12.9, "0:12"), (90, "1:30"), (3600, "1:00:00"), (-3, "0:00")])
    func rulerTextDropsTheTenths(seconds: Double, expected: String) {
        #expect(TimelineTime.rulerText(seconds: seconds) == expected)
    }

    @Test func rangeTextJoinsWithAnEnDash() {
        #expect(TimelineTime.rangeText(start: 12.4, end: 16) == "0:12.4 – 0:16.0")
    }
}
