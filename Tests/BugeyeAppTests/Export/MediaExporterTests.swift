@preconcurrency import AVFoundation
import BugeyeCore
import BugeyeTestSupport
import CoreMedia
import Foundation
import Testing

@testable import BugeyeApp

/// MP4 export (export §5.3, §7), behind `EncoderProbe` (X9, X11).
@Suite struct MediaExporterTests {
    private func sample(_ frame: PixelBuffer, _ x: Int, _ y: Int) throws -> RGBA8 {
        try #require(frame.pixel(x: x, y: y))
    }

    @Test(.enabled(EncoderProbe.noH264) { await EncoderProbe.shouldRun(.h264) })
    func aZoomOnTheTopLeftQuadrantFillsTheOutputAndItsTagsAreBT709() async throws {
        let dir = try TempDirectory()
        defer { dir.remove() }
        let source = try await SyntheticMovie.write(
            to: dir.file("source.mov"), width: 640, height: 360, duration: 3, tone: true)
        let work = try ExportFixtures.workFolder(in: dir)
        let progress = ProgressLog()
        let output = try await MediaExporter().export(
            ExportFixtures.job(
                source: source, edit: ExportFixtures.edit(width: 640, height: 360, duration: 3),
                format: .mp4(captions: .off), work: work, composer: { ZoomTopLeftComposer(outputSize: $0) }),
            progress: progress.report)

        #expect(output.file == work.appendingPathComponent("\(ExportFixtures.stem).mp4"))
        #expect(output.sidecar == nil)
        #expect(output.pixelSize == Size2D(width: 640, height: 360))
        #expect(abs(output.duration - 3) < 0.001)
        #expect(ExportFixtures.contents(work) == ["\(ExportFixtures.stem).mp4"])
        let preview = try #require(output.preview)
        #expect(preview.width == 640 || preview.width == CaptureEvent.previewMaxWidth)

        let reference = try await FrameSampling.frame(source, at: 0.5)
        let topLeft = try sample(reference, 160, 90)
        let zoomed = try await FrameSampling.frame(output.file, at: 1.5)
        for (x, y) in [(16, 16), (624, 16), (320, 180), (16, 300), (624, 300)] {
            let pixel = try sample(zoomed, x, y)
            #expect(FrameSampling.isClose(pixel, topLeft, within: 8), "(\(x), \(y)): \(pixel) vs \(topLeft)")
        }
        let plain = try await FrameSampling.frame(output.file, at: 0.5)
        for (x, y) in [(160, 90), (480, 90), (160, 250), (480, 250)] {
            let expected = try sample(reference, x, y)
            #expect(FrameSampling.isClose(try sample(plain, x, y), expected, within: 8), "(\(x), \(y))")
        }

        let format = try await ExportFixtures.videoFormat(output.file)
        #expect(format.size == CGSize(width: 640, height: 360))
        #expect(format.primaries == (kCMFormatDescriptionColorPrimaries_ITU_R_709_2 as String))
        #expect(format.codec == kCMVideoCodecType_H264)
        let audio = try await AVURLAsset(url: output.file).loadTracks(withMediaType: .audio)
        #expect(audio.count == 1)

        let values = progress.all
        #expect(values.first == 0)
        #expect(values.last == 1)
        #expect(values == values.sorted())
    }

    @Test(.enabled(EncoderProbe.noH264) { await EncoderProbe.shouldRun(.h264) })
    func aTrimCutsTheEndsFrameAccurately() async throws {
        let dir = try TempDirectory()
        defer { dir.remove() }
        let source = try await SyntheticMovie.write(to: dir.file("source.mov"), width: 640, height: 360, duration: 3)
        let work = try ExportFixtures.workFolder(in: dir)
        let output = try await MediaExporter().export(
            ExportFixtures.job(
                source: source,
                edit: ExportFixtures.edit(
                    width: 640, height: 360, duration: 3, trim: MediaRange(start: 0.5, end: 2.5)),
                format: .mp4(captions: .off), work: work),
            progress: { _ in })
        #expect(abs(output.duration - 2) < 0.001)
        let duration = try await AVURLAsset(url: output.file).load(.duration).seconds
        #expect(abs(duration - 2) <= 1.0 / 30 + 0.001, "duration \(duration)")
        let first = try await FrameSampling.frame(output.file, at: 0)
        let counter = SyntheticMovie.counter(in: first)
        #expect(abs(counter - 15) <= 1, "first frame \(counter)")
    }

    @Test(.enabled(EncoderProbe.noHEVC) { await EncoderProbe.shouldRun(.hevc) })
    func anHEVCSourceGivesAnHEVCOutput() async throws {
        let dir = try TempDirectory()
        defer { dir.remove() }
        let source = try await SyntheticMovie.write(
            to: dir.file("source.mov"), width: 640, height: 360, duration: 1, codec: .hevc)
        let work = try ExportFixtures.workFolder(in: dir)
        let output = try await MediaExporter().export(
            ExportFixtures.job(
                source: source, edit: ExportFixtures.edit(width: 640, height: 360, duration: 1),
                format: .mp4(captions: .burnedIn), work: work),
            progress: { _ in })
        let format = try await ExportFixtures.videoFormat(output.file)
        #expect(format.codec == kCMVideoCodecType_HEVC)
        #expect(format.size == CGSize(width: 640, height: 360))
    }

    @Test(.enabled(EncoderProbe.noH264) { await EncoderProbe.shouldRun(.h264) })
    func aSidecarExportWritesTheJobsSubtitlesBesideTheMovie() async throws {
        let dir = try TempDirectory()
        defer { dir.remove() }
        let source = try await SyntheticMovie.write(to: dir.file("source.mov"), width: 320, height: 180, duration: 1)
        let work = try ExportFixtures.workFolder(in: dir)
        let subtitles = "1\n00:00:00,000 --> 00:00:00,900\nChoose Export… in Keynote\n\n"
        let output = try await MediaExporter().export(
            ExportFixtures.job(
                source: source, edit: ExportFixtures.edit(width: 320, height: 180, duration: 1),
                format: .mp4(captions: .sidecar), work: work, subtitles: subtitles),
            progress: { _ in })
        let sidecar = try #require(output.sidecar)
        #expect(sidecar == work.appendingPathComponent("\(ExportFixtures.stem).srt"))
        #expect(try Data(contentsOf: sidecar) == Data(subtitles.utf8))
        #expect(ExportFixtures.contents(work) == ["\(ExportFixtures.stem).mp4", "\(ExportFixtures.stem).srt"])
    }

    @Test func aTextFileIsUnreadable() async throws {
        let dir = try TempDirectory()
        defer { dir.remove() }
        let text = dir.file("notes.mov")
        try Data("not a movie".utf8).write(to: text)
        let work = try ExportFixtures.workFolder(in: dir)
        for format in [ExportFormat.mp4(captions: .off), .gif(width: .w480, fps: 15, burnCaptions: false)] {
            await #expect(throws: ExportError.sourceUnreadable) {
                _ = try await MediaExporter().export(
                    ExportFixtures.job(
                        source: text, edit: ExportFixtures.edit(width: 640, height: 360, duration: 3), format: format,
                        work: work),
                    progress: { _ in })
            }
        }
        #expect(ExportFixtures.contents(work).isEmpty)
    }

    @Test(.enabled(EncoderProbe.noH264) { await EncoderProbe.shouldRun(.h264) })
    func tenMegabytesFreeIsNotEnoughAndNothingIsWritten() async throws {
        let dir = try TempDirectory()
        defer { dir.remove() }
        let source = try await SyntheticMovie.write(to: dir.file("source.mov"), width: 320, height: 180, duration: 1)
        let work = try ExportFixtures.workFolder(in: dir)
        let exporter = MediaExporter(freeBytes: { _ in 10_000_000 })
        for format in [ExportFormat.mp4(captions: .off), .gif(width: .w480, fps: 15, burnCaptions: false)] {
            await #expect(throws: ExportError.notEnoughSpace) {
                _ = try await exporter.export(
                    ExportFixtures.job(
                        source: source, edit: ExportFixtures.edit(width: 320, height: 180, duration: 1),
                        format: format, work: work),
                    progress: { _ in })
            }
        }
        #expect(ExportFixtures.contents(work).isEmpty)
    }

    @Test(.enabled(EncoderProbe.noH264) { await EncoderProbe.shouldRun(.h264) })
    func aClockPastTheDeadlineTimesOutAndLeavesNothing() async throws {
        let dir = try TempDirectory()
        defer { dir.remove() }
        let source = try await SyntheticMovie.write(to: dir.file("source.mov"), width: 320, height: 180, duration: 1)
        let work = try ExportFixtures.workFolder(in: dir)
        let exporter = MediaExporter(clock: JumpingClock())
        for format in [ExportFormat.mp4(captions: .off), .gif(width: .w480, fps: 15, burnCaptions: false)] {
            await #expect(throws: ExportError.timedOut) {
                _ = try await exporter.export(
                    ExportFixtures.job(
                        source: source, edit: ExportFixtures.edit(width: 320, height: 180, duration: 1),
                        format: format, work: work),
                    progress: { _ in })
            }
        }
        #expect(ExportFixtures.contents(work).isEmpty)
    }

    /// Cancelling mid-export: `cancelled`, an empty work folder, and every composition request the compositor
    /// started was finished, failed or cancelled (spec §7's compositor test).
    @Test(.enabled(EncoderProbe.noH264) { await EncoderProbe.shouldRun(.h264) })
    func cancellingMidExportLeavesAnEmptyFolderAndNoRequestUnfinished() async throws {
        let dir = try TempDirectory()
        defer { dir.remove() }
        let source = try await SyntheticMovie.write(to: dir.file("source.mov"), width: 640, height: 360, duration: 12)
        let work = try ExportFixtures.workFolder(in: dir)
        let composer = CountingComposer(FakeFrameComposer(outputSize: Size2D(width: 640, height: 360)))
        let events = CompositorEvents()
        var exporter = MediaExporter()
        exporter.compositorObserver = events.observer
        let job = ExportFixtures.job(
            source: source, edit: ExportFixtures.edit(width: 640, height: 360, duration: 12),
            format: .mp4(captions: .off), work: work, composer: { _ in composer })
        let task = Task { try await exporter.export(job, progress: { _ in }) }
        let limit = ContinuousClock.now + .seconds(60)
        while composer.frames < 10, ContinuousClock.now < limit { try await Task.sleep(for: .milliseconds(10)) }
        #expect(composer.frames >= 10, "the export never started composing")
        task.cancel()
        let result = await task.result
        switch result {
        case .success: Issue.record("the export finished before it was cancelled; make the source longer")
        case .failure(let error): #expect(error as? ExportError == .cancelled)
        }
        #expect(ExportFixtures.contents(work).isEmpty)
        let settle = ContinuousClock.now + .seconds(5)
        while events.ended < events.count(.started), ContinuousClock.now < settle {
            try await Task.sleep(for: .milliseconds(20))
        }
        #expect(events.count(.started) > 0)
        #expect(
            events.ended == events.count(.started),
            "started \(events.count(.started)), finished \(events.count(.finished)), failed \(events.count(.failed)), cancelled \(events.count(.cancelled))"
        )
    }

    /// A cancel that arrives after rendering (during the preview frame or the GIF's finalize) still throws
    /// `cancelled` and removes the output (PR #49 final review I1, contracts §4.5).
    @Test(.enabled(EncoderProbe.noH264) { await EncoderProbe.shouldRun(.h264) })
    func aCancelAfterRenderingStillCancelsAndRemovesTheOutput() async throws {
        let dir = try TempDirectory()
        defer { dir.remove() }
        let source = try await SyntheticMovie.write(to: dir.file("source.mov"), width: 320, height: 180, duration: 1)
        let work = try ExportFixtures.workFolder(in: dir)
        for format in [ExportFormat.mp4(captions: .off), .gif(width: .w480, fps: 10, burnCaptions: false)] {
            let handle = TaskHandle()
            var exporter = MediaExporter()
            exporter.afterRender = { handle.cancel() }
            let job = ExportFixtures.job(
                source: source, edit: ExportFixtures.edit(width: 320, height: 180, duration: 1), format: format,
                work: work)
            let task = Task { try await exporter.export(job, progress: { _ in }) }
            handle.set(task)
            switch await task.result {
            case .success: Issue.record("\(format): a cancel after rendering returned the output")
            case .failure(let error): #expect(error as? ExportError == .cancelled, "\(format)")
            }
            #expect(ExportFixtures.contents(work).isEmpty, "\(format)")
        }
    }

    @Test func underCancellationTheDeadlineStillWinsAndAnythingElseIsCancelled() async {
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return (
                MediaExporter.map(ExportError.timedOut), MediaExporter.map(ExportError.encoderFailed),
                MediaExporter.map(SyntheticMovie.Failure("x"))
            )
        }
        let (timedOut, encoder, other) = await task.value
        #expect(timedOut == .timedOut)
        #expect(encoder == .cancelled)
        #expect(other == .cancelled)
    }

    @Test func progressNeverGoesBackAndTheFinalOneAlwaysGoesOut() {
        let log = ProgressLog()
        let progress = ExportProgress(log.report)
        progress.report(0)
        progress.report(0.5)
        progress.report(0.2)
        progress.report(.nan)
        progress.report(1)
        progress.report(1)
        #expect(log.all == [0, 1])
    }

    @Test func errorsMapTheDeadlineFirstThenCancellation() {
        #expect(MediaExporter.map(ExportError.timedOut) == .timedOut)
        #expect(MediaExporter.map(CancellationError()) == .cancelled)
        #expect(MediaExporter.map(ExportError.notEnoughSpace) == .notEnoughSpace)
        #expect(MediaExporter.map(SyntheticMovie.Failure("x")) == .encoderFailed)
    }
}
