@preconcurrency import AVFoundation
import BugeyeCore
import BugeyeTestSupport
import Foundation
import MacAdapters
import Testing

@testable import BugeyeApp

/// GIF export (export §5.4, §7), behind `EncoderProbe` (the source is a synthetic H.264 movie).
@Suite struct GifExportTests {
    @Test(.enabled(EncoderProbe.noH264) { await EncoderProbe.shouldRun(.h264) })
    func w480AtFifteenFramesASecondOverATwoSecondTrim() async throws {
        let dir = try TempDirectory()
        defer { dir.remove() }
        let source = try await SyntheticMovie.write(to: dir.file("source.mov"), width: 640, height: 360, duration: 3)
        let work = try ExportFixtures.workFolder(in: dir)
        let progress = ProgressLog()
        let output = try await MediaExporter().export(
            ExportFixtures.job(
                source: source,
                edit: ExportFixtures.edit(
                    width: 640, height: 360, duration: 3, trim: MediaRange(start: 0.5, end: 2.5)),
                format: .gif(width: .w480, fps: 15, burnCaptions: false), work: work),
            progress: progress.report)
        #expect(output.file == work.appendingPathComponent("\(ExportFixtures.stem).gif"))
        #expect(output.pixelSize == Size2D(width: 480, height: 270))
        #expect(output.sidecar == nil)
        #expect(output.preview != nil)
        #expect(ExportFixtures.contents(work) == ["\(ExportFixtures.stem).gif"])
        let info = try ExportFixtures.gifInfo(output.file)
        #expect(info.frames == 30)
        #expect(info.width == 480 && info.height == 270)
        #expect(info.loop == 0)
        let expected = GifPlan.delays(count: 30, fps: 15).map { Double($0) / 100 }
        #expect(Array(expected.prefix(6)) == [0.07, 0.06, 0.07, 0.07, 0.06, 0.07])
        #expect(info.delays.count == expected.count)
        for (actual, wanted) in zip(info.delays, expected) { #expect(abs(actual - wanted) < 0.001) }
        #expect(progress.all.first == 0 && progress.all.last == 1)

        // The first frame is source time 0.5 s: the top-left quadrant is red.
        let frame = try FrameSampling.firstGifFrame(output.file)
        #expect(FrameSampling.isRedish(try #require(frame.pixel(x: 120, y: 60))))
    }

    @Test(.enabled(EncoderProbe.noH264) { await EncoderProbe.shouldRun(.h264) })
    func originalKeepsTheSourceSizeAndASmallSourceIsNeverScaledUp() async throws {
        let dir = try TempDirectory()
        defer { dir.remove() }
        let wide = try await SyntheticMovie.write(to: dir.file("wide.mov"), width: 640, height: 360, duration: 1)
        let small = try await SyntheticMovie.write(to: dir.file("small.mov"), width: 400, height: 300, duration: 1)
        let work = try ExportFixtures.workFolder(in: dir)

        let original = try await MediaExporter().export(
            ExportFixtures.job(
                source: wide, edit: ExportFixtures.edit(width: 640, height: 360, duration: 1),
                format: .gif(width: .original, fps: 10, burnCaptions: false), work: work),
            progress: { _ in })
        #expect(original.pixelSize == Size2D(width: 640, height: 360))
        let originalInfo = try ExportFixtures.gifInfo(original.file)
        #expect(originalInfo.width == 640 && originalInfo.height == 360)
        #expect(originalInfo.frames == 10)
        try FileManager.default.removeItem(at: original.file)

        let kept = try await MediaExporter().export(
            ExportFixtures.job(
                source: small, edit: ExportFixtures.edit(width: 400, height: 300, duration: 1),
                format: .gif(width: .w720, fps: 10, burnCaptions: false), work: work),
            progress: { _ in })
        #expect(kept.pixelSize == Size2D(width: 400, height: 300))
        let keptInfo = try ExportFixtures.gifInfo(kept.file)
        #expect(keptInfo.width == 400 && keptInfo.height == 300)
    }

    @Test(.enabled(EncoderProbe.noH264) { await EncoderProbe.shouldRun(.h264) })
    func cancellingAGIFLeavesAnEmptyFolder() async throws {
        let dir = try TempDirectory()
        defer { dir.remove() }
        let source = try await SyntheticMovie.write(to: dir.file("source.mov"), width: 640, height: 360, duration: 10)
        let work = try ExportFixtures.workFolder(in: dir)
        let composer = CountingComposer(FakeFrameComposer(outputSize: Size2D(width: 640, height: 360)))
        let job = ExportFixtures.job(
            source: source, edit: ExportFixtures.edit(width: 640, height: 360, duration: 10),
            format: .gif(width: .original, fps: 24, burnCaptions: false), work: work, composer: { _ in composer })
        let task = Task { try await MediaExporter().export(job, progress: { _ in }) }
        let limit = ContinuousClock.now + .seconds(60)
        while composer.frames < 5, ContinuousClock.now < limit { try await Task.sleep(for: .milliseconds(5)) }
        task.cancel()
        let result = await task.result
        switch result {
        case .success: Issue.record("the GIF finished before it was cancelled; make the source longer")
        case .failure(let error): #expect(error as? ExportError == .cancelled)
        }
        #expect(ExportFixtures.contents(work).isEmpty)
    }

    @Test func aGifFrameIsBlackUnderAListWithoutTheFrame() throws {
        let image = try #require(
            MediaExporter.gifFrame(
                DisplayList(size: Size2D(width: 8, height: 8), commands: []), source: nil, width: 8,
                height: 8))
        let pixels = try #require(PixelBufferImages.pixelBuffer(image))
        #expect(pixels.pixel(x: 4, y: 4) == RGBA8(red: 0, green: 0, blue: 0))
    }
}
