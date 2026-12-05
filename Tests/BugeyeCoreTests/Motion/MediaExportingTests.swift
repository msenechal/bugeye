import BugeyeCore
import Foundation
import Testing

@Suite struct GifPlanTests {
    let sources = [
        Size2D(width: 2560, height: 1440), Size2D(width: 1280, height: 800), Size2D(width: 400, height: 300),
    ]

    @Test func presetWidthsScaleDownWithRoundedHeights() {
        #expect(
            sources.map { GifPlan.outputSize(source: $0, width: .w480) } == [
                Size2D(width: 480, height: 270), Size2D(width: 480, height: 300), Size2D(width: 400, height: 300),
            ])
        #expect(
            sources.map { GifPlan.outputSize(source: $0, width: .w720) } == [
                Size2D(width: 720, height: 405), Size2D(width: 720, height: 450), Size2D(width: 400, height: 300),
            ])
        #expect(sources.map { GifPlan.outputSize(source: $0, width: .original) } == sources)
    }

    @Test func neverUpscalesAndKeepsAtLeastOnePixel() {
        #expect(
            GifPlan.outputSize(source: Size2D(width: 480, height: 10), width: .w720) == Size2D(width: 480, height: 10))
        #expect(
            GifPlan.outputSize(source: Size2D(width: 5000, height: 2), width: .w480) == Size2D(width: 480, height: 1))
        // 1366 × 768 at 480: 269.86 → 270.
        #expect(
            GifPlan.outputSize(source: Size2D(width: 1366, height: 768), width: .w480)
                == Size2D(width: 480, height: 270))
    }

    @Test func theBudgetShrinksA60SecondOriginal() {
        let size = Size2D(width: 2560, height: 1440)
        // 900 frames × 3 686 400 px = 3.32e9; √(1.5e8 ÷ 3.31776e9) = 0.21263…
        #expect(GifPlan.budgetedSize(size, duration: 60, fps: 15) == Size2D(width: 544, height: 306))
        let budgeted = GifPlan.budgetedSize(size, duration: 60, fps: 15)
        #expect(budgeted.width * budgeted.height * 900 <= Double(GifPlan.pixelBudget))
        #expect(GifPlan.pixelBudget == 150_000_000)
    }

    @Test func underTheBudgetNothingChanges() {
        let size = Size2D(width: 480, height: 270)
        #expect(GifPlan.budgetedSize(size, duration: 10, fps: 15) == size)
        #expect(GifPlan.budgetedSize(size, duration: 0, fps: 15) == size)
    }

    @Test func theBudgetKeepsAtLeastSixteenPixelsWide() {
        let tall = Size2D(width: 20, height: 100_000)
        let budgeted = GifPlan.budgetedSize(tall, duration: 60, fps: 24)
        #expect(budgeted.width == 16)
    }

    @Test func framesTimesStopBeforeTheDuration() {
        #expect(GifPlan.frameTimes(duration: 0.5, fps: 10) == [0, 0.1, 0.2, 0.3, 0.4])
        #expect(GifPlan.frameTimes(duration: 0.51, fps: 10).count == 6)
        #expect(GifPlan.frameTimes(duration: 0, fps: 10) == [])
        #expect(GifPlan.frameTimes(duration: 1, fps: 0) == [])
        #expect(GifPlan.frameTimes(duration: 1, fps: 24).count == 24)
    }

    @Test func delaysSpreadCentisecondsOverTheFrameRate() {
        #expect(GifPlan.delays(count: 10, fps: 10) == Array(repeating: 10, count: 10))
        #expect(GifPlan.delays(count: 6, fps: 15) == [7, 6, 7, 7, 6, 7])
        #expect(GifPlan.delays(count: 6, fps: 24) == [4, 4, 5, 4, 4, 4])
        for fps in [10, 15, 24] {
            #expect(GifPlan.delays(count: fps, fps: fps).reduce(0, +) == 100, "fps \(fps)")
            #expect(GifPlan.delays(count: fps * 3, fps: fps).reduce(0, +) == 300, "fps \(fps)")
        }
        #expect(GifPlan.delays(count: 0, fps: 15) == [])
        // 8 fps: 12.5 rounds half away from zero (final review M5).
        #expect(GifPlan.delays(count: 4, fps: 8) == [13, 12, 13, 12])
    }
}

@Suite struct ExportValuesTests {
    @Test func errorDescriptionsAreSettled() {
        #expect(ExportError.cancelled.errorDescription == nil)
        #expect(ExportError.sourceUnreadable.errorDescription == "The recording couldn't be read.")
        #expect(ExportError.notEnoughSpace.errorDescription == "There isn't enough disk space to export it.")
        #expect(ExportError.encoderFailed.errorDescription == "The video couldn't be encoded.")
        #expect(ExportError.timedOut.errorDescription == "Exporting took too long and was stopped.")
    }

    @Test func rawValuesAreStable() {
        #expect(CaptionExport.allCases.map(\.rawValue) == ["off", "burnedIn", "sidecar"])
        #expect(GifWidth.allCases.map(\.rawValue) == [480, 720, 0])
    }

    @Test func aJobHasNoSubtitlesByDefault() {
        let edit = RecordingEdit(
            capture: CaptureID(), duration: 2,
            geometry: VideoGeometry(
                pixelSize: Size2D(width: 4, height: 4), pointSize: Size2D(width: 4, height: 4), frameRate: 30))
        let job = ExportJob(
            source: URL(fileURLWithPath: "/tmp/a.mp4"), edit: edit, format: .mp4(captions: .off),
            workFolder: URL(fileURLWithPath: "/tmp/work"), stem: "Recording (edited)",
            composer: { _ in fatalError("not called") })
        #expect(job.subtitles == nil)
        #expect(job.format == .mp4(captions: .off))
        #expect(
            ExportFormat.gif(width: .w480, fps: 15, burnCaptions: true)
                != .gif(width: .w480, fps: 10, burnCaptions: true))
    }
}
