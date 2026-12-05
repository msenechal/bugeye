import BugeyeCore
import Testing

@testable import RecordingCore

@Suite struct ExportBudgetTests {
    // MARK: Disk estimates (export X7)

    @Test func anMP4NeedsTwiceTheTrimmedShareOfTheSourcePlus100MB() {
        // 2 × 500 MB × (30 ÷ 60) + 100 MB.
        #expect(ExportBudget.mp4Bytes(sourceBytes: 500_000_000, trim: 30, duration: 60) == 600_000_000)
        // The whole source: 2 × 500 MB + 100 MB.
        #expect(ExportBudget.mp4Bytes(sourceBytes: 500_000_000, trim: 60, duration: 60) == 1_100_000_000)
    }

    @Test func anMP4EstimateNeverUsesMoreThanTheWholeSourceOrLessThanTheMargin() {
        #expect(ExportBudget.mp4Bytes(sourceBytes: 500_000_000, trim: 90, duration: 60) == 1_100_000_000)
        #expect(ExportBudget.mp4Bytes(sourceBytes: 500_000_000, trim: -1, duration: 60) == 100_000_000)
        #expect(ExportBudget.mp4Bytes(sourceBytes: -5, trim: 30, duration: 60) == 100_000_000)
    }

    @Test func anMP4WithAnUnknownDurationCountsTheWholeSource() {
        #expect(ExportBudget.mp4Bytes(sourceBytes: 500_000_000, trim: 30, duration: 0) == 1_100_000_000)
        #expect(ExportBudget.mp4Bytes(sourceBytes: 500_000_000, trim: 30, duration: .nan) == 1_100_000_000)
        #expect(ExportBudget.mp4Bytes(sourceBytes: 500_000_000, trim: .infinity, duration: 60) == 1_100_000_000)
    }

    @Test func aGIFNeedsPointThreeBytesPerPixelPerFramePlus100MB() {
        // 0.3 × 480 × 270 × 30 + 100 MB.
        #expect(ExportBudget.gifBytes(size: Size2D(width: 480, height: 270), frames: 30) == 101_166_400)
        #expect(ExportBudget.gifBytes(size: Size2D(width: 480, height: 270), frames: 0) == 100_000_000)
        #expect(ExportBudget.gifBytes(size: Size2D(width: .nan, height: 270), frames: 30) == 100_000_000)
    }

    @Test func hugeInputsSaturateInsteadOfTrapping() {
        #expect(ExportBudget.mp4Bytes(sourceBytes: .max, trim: 60, duration: 60) == .max)
        #expect(ExportBudget.mp4Bytes(sourceBytes: .max / 2, trim: 60, duration: 60) == .max)
        #expect(ExportBudget.gifBytes(size: Size2D(width: 1e12, height: 1e12), frames: 1_000_000) == .max)
        #expect(ExportBudget.gifBytes(size: Size2D(width: .infinity, height: 10), frames: 3) == 100_000_000)
    }

    @Test func aGIFWithANegativeSideCountsNothing() {
        #expect(ExportBudget.gifBytes(size: Size2D(width: -480, height: -270), frames: 30) == 100_000_000)
        #expect(ExportBudget.gifBytes(size: Size2D(width: 480, height: -270), frames: 30) == 100_000_000)
    }

    @Test func aHugeDurationGetsAYearAtMost() {
        #expect(ExportBudget.deadline(outputDuration: 1e300) == ExportBudget.maximumDeadline)
        #expect(ExportBudget.maximumDeadline == 365 * 86_400)
    }

    @Test func aSourceUnderTwoPixelsIsNeverExceeded() {
        #expect(
            ExportBudget.previewSize(viewPixels: Size2D(width: 500, height: 500), source: Size2D(width: 1, height: 1))
                == Size2D(width: 1, height: 1))
        let thin = ExportBudget.previewSize(
            viewPixels: Size2D(width: 500, height: 500), source: Size2D(width: 1, height: 1000))
        #expect(thin.width <= 1 && thin.height <= 1000)
    }

    @Test func spaceIsEnoughFromTheEstimateUpAndUnknownSpaceDoesNotBlock() {
        #expect(ExportBudget.hasSpace(needed: 600, free: 600))
        #expect(!ExportBudget.hasSpace(needed: 600, free: 599))
        #expect(ExportBudget.hasSpace(needed: 600, free: nil))
    }

    // MARK: Deadline (export X7)

    @Test func theDeadlineIsTwoMinutesOrFourTimesTheOutput() {
        #expect(ExportBudget.deadline(outputDuration: 10) == 120)
        #expect(ExportBudget.deadline(outputDuration: 30) == 120)
        #expect(ExportBudget.deadline(outputDuration: 60) == 240)
        #expect(ExportBudget.deadline(outputDuration: -3) == 120)
        #expect(ExportBudget.deadline(outputDuration: .nan) == 120)
        #expect(ExportBudget.deadline(outputDuration: .infinity) == 120)
    }

    // MARK: Preview size (export X5, §4)

    @Test func aViewWiderThanTheSourceAspectFitsByHeight() {
        let size = ExportBudget.previewSize(
            viewPixels: Size2D(width: 2000, height: 720), source: Size2D(width: 2560, height: 1440))
        #expect(size == Size2D(width: 1280, height: 720))
    }

    @Test func aViewTallerThanTheSourceAspectFitsByWidth() {
        let size = ExportBudget.previewSize(
            viewPixels: Size2D(width: 1000, height: 1000), source: Size2D(width: 2560, height: 1440))
        // 1000 × 562.5 → evened down.
        #expect(size == Size2D(width: 1000, height: 562))
    }

    @Test func thePreviewIsNeverLargerThanTheSource() {
        let size = ExportBudget.previewSize(
            viewPixels: Size2D(width: 5000, height: 3000), source: Size2D(width: 1280, height: 720))
        #expect(size == Size2D(width: 1280, height: 720))
    }

    @Test func bothSidesAreEvenAndNeverLargerThanAnOddSource() {
        let size = ExportBudget.previewSize(
            viewPixels: Size2D(width: 5000, height: 5000), source: Size2D(width: 641, height: 361))
        #expect(size == Size2D(width: 640, height: 360))
        let small = ExportBudget.previewSize(
            viewPixels: Size2D(width: 333, height: 999), source: Size2D(width: 640, height: 360))
        #expect(small.width.truncatingRemainder(dividingBy: 2) == 0)
        #expect(small.height.truncatingRemainder(dividingBy: 2) == 0)
        #expect(small.width <= 333)
    }

    @Test func theAspectIsKeptWithinTwoPixelsPerSide() {
        let source = Size2D(width: 2560, height: 1440)
        for width in stride(from: 100.0, through: 2600, by: 37) {
            let size = ExportBudget.previewSize(viewPixels: Size2D(width: width, height: 5000), source: source)
            let exactHeight = size.width * source.height / source.width
            #expect(abs(size.height - exactHeight) <= 2, "width \(width)")
            #expect(size.width <= source.width && size.height <= source.height)
        }
    }

    @Test func anEmptyOrBrokenViewGetsTheSmallestPreviewAndAnEmptySourceGetsNothing() {
        let source = Size2D(width: 2560, height: 1440)
        #expect(ExportBudget.previewSize(viewPixels: .zero, source: source) == Size2D(width: 2, height: 2))
        #expect(
            ExportBudget.previewSize(viewPixels: Size2D(width: .nan, height: 10), source: source)
                == Size2D(width: 2, height: 2))
        #expect(ExportBudget.previewSize(viewPixels: Size2D(width: 100, height: 100), source: .zero) == .zero)
        // A tiny view still gives at least 2 × 2.
        #expect(
            ExportBudget.previewSize(viewPixels: Size2D(width: 1, height: 1), source: source)
                == Size2D(width: 2, height: 2))
    }
}
