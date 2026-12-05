@preconcurrency import AVFoundation
import BugeyeCore
import CoreGraphics
import Foundation
import ImageIO
import MacAdapters
import RecordingCore
import Synchronization
import UniformTypeIdentifiers

/// Renders one export into the job's work folder (export §5.3, §5.4): an MP4 through `AVAssetExportSession` and
/// `FrameCompositor`, or a GIF composed frame by frame. The timeline delivers what it returns (contracts N11); the
/// files carry no attributes (X13). Never on the main actor. Cancellation, the deadline and any failure remove
/// every file the export made.
struct MediaExporter: MediaExporting {
    /// Free bytes on the volume of a folder; nil when it can't be asked (X7, plan P3).
    let freeBytes: @Sendable (URL) -> Int64?
    /// The deadline's clock (X7, plan P5).
    let clock: any Clock<Duration>
    /// Test seam (plan P6): told what happened to each composition request of an MP4 export.
    var compositorObserver: (@Sendable (FrameCompositor.Event) -> Void)?
    /// Test seam: runs once the output is rendered, before the export returns (PR #49 final review I1).
    var afterRender: (@Sendable () async -> Void)?

    /// `freeBytes` and `clock` are test seams (X7).
    init(
        freeBytes: @escaping @Sendable (URL) -> Int64? = MediaExporter.volumeFreeBytes,
        clock: any Clock<Duration> = ContinuousClock()
    ) {
        self.freeBytes = freeBytes
        self.clock = clock
    }

    static func volumeFreeBytes(_ url: URL) -> Int64? {
        (try? url.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]))?
            .volumeAvailableCapacityForImportantUsage
    }

    func export(_ job: ExportJob, progress: @escaping @Sendable (Double) -> Void) async throws(ExportError)
        -> ExportOutput
    {
        let started = ContinuousClock.now
        let edit = job.edit.normalized()
        let reporter = ExportProgress(progress)
        let before = Self.contents(of: job.workFolder)
        let deadline = clock.exportDeadline(after: ExportBudget.deadline(outputDuration: edit.outputDuration))
        do {
            let output = try await Self.racing(deadline) { [self] in
                switch job.format {
                case .mp4(let captions):
                    return try await exportMP4(
                        job, edit: edit, captions: captions, deadline: deadline, reporter: reporter)
                case .gif(let width, let fps, _):
                    return try await exportGIF(
                        job, edit: edit, width: width, fps: fps, deadline: deadline, reporter: reporter)
                }
            }
            await afterRender?()
            // A cancel during the preview frame or the GIF's finalize still cancels (PR #49 final review I1).
            try Task.checkCancellation()
            reporter.report(1)
            ExportLog.done(elapsed: ContinuousClock.now - started, outputSeconds: output.duration)
            return output
        } catch {
            Self.removeNew(in: job.workFolder, keeping: before)
            let mapped = Self.map(error)
            if mapped == .cancelled { ExportLog.cancelled() } else { ExportLog.failed(mapped) }
            throw mapped
        }
    }

    // MARK: MP4 (§5.3)

    private func exportMP4(
        _ job: ExportJob, edit: RecordingEdit, captions: CaptionExport, deadline: Deadline, reporter: ExportProgress
    ) async throws -> ExportOutput {
        let asset = AVURLAsset(url: job.source)
        let video = try await Self.loadVideo(asset)
        let needed = ExportBudget.mp4Bytes(
            sourceBytes: Self.fileSize(job.source), trim: edit.trim.duration, duration: edit.duration)
        guard ExportBudget.hasSpace(needed: needed, free: freeBytes(job.workFolder)) else {
            throw ExportError.notEnoughSpace
        }
        let size = Size2D(width: video.size.width, height: video.size.height)
        let composer = job.composer(size)
        ExportLog.started(job.format, size: composer.outputSize, seconds: edit.trim.duration)
        let composition = try await CompositionBuilder.videoComposition(
            asset: asset, composer: composer, observer: compositorObserver)
        let preset =
            video.codec == kCMVideoCodecType_HEVC
            ? AVAssetExportPresetHEVCHighestQuality : AVAssetExportPresetHighestQuality
        guard let session = AVAssetExportSession(asset: asset, presetName: preset) else {
            throw ExportError.encoderFailed
        }
        session.videoComposition = composition
        session.timeRange = CMTimeRange(
            start: CMTime(seconds: edit.trim.start, preferredTimescale: 600),
            end: CMTime(seconds: edit.trim.end, preferredTimescale: 600))
        session.shouldOptimizeForNetworkUse = true
        let file = job.workFolder.appendingPathComponent("\(job.stem).mp4")
        if deadline.isPast() { throw ExportError.timedOut }
        reporter.report(0)

        let states = UncheckedBox(session)
        let monitor = Task {
            for await state in states.value.states(updateInterval: 0.1) {
                if case .exporting(let fraction) = state { reporter.report(fraction.fractionCompleted * 0.98) }
            }
        }
        defer { monitor.cancel() }
        do {
            try await session.export(to: file, as: .mp4)
        } catch {
            if Task.isCancelled { throw CancellationError() }
            throw ExportError.encoderFailed
        }
        try Task.checkCancellation()

        var sidecar: URL?
        if captions == .sidecar {
            let srt = job.workFolder.appendingPathComponent("\(job.stem).srt")
            do { try Data((job.subtitles ?? "").utf8).write(to: srt) } catch { throw ExportError.encoderFailed }
            sidecar = srt
        }
        let preview = await Self.previewFrame(of: file)
        return ExportOutput(
            file: file, sidecar: sidecar, duration: edit.trim.duration, pixelSize: composer.outputSize, preview: preview
        )
    }

    // MARK: GIF (§5.4)

    private func exportGIF(
        _ job: ExportJob, edit: RecordingEdit, width: GifWidth, fps requested: Int, deadline: Deadline,
        reporter: ExportProgress
    ) async throws -> ExportOutput {
        let asset = AVURLAsset(url: job.source)
        let video = try await Self.loadVideo(asset)
        let fps = max(1, requested)
        let planned = GifPlan.budgetedSize(
            GifPlan.outputSize(source: Size2D(width: video.size.width, height: video.size.height), width: width),
            duration: edit.trim.duration, fps: fps)
        let pixelWidth = max(1, Int(planned.width.rounded()))
        let pixelHeight = max(1, Int(planned.height.rounded()))
        let size = Size2D(width: Double(pixelWidth), height: Double(pixelHeight))
        let offsets = GifPlan.frameTimes(duration: edit.trim.duration, fps: fps)
        let delays = GifPlan.delays(count: offsets.count, fps: fps)
        guard !offsets.isEmpty else { throw ExportError.sourceUnreadable }
        guard
            ExportBudget.hasSpace(
                needed: ExportBudget.gifBytes(size: size, frames: offsets.count), free: freeBytes(job.workFolder))
        else { throw ExportError.notEnoughSpace }
        let composer = job.composer(size)
        ExportLog.started(job.format, size: size, seconds: edit.trim.duration)
        if deadline.isPast() { throw ExportError.timedOut }
        reporter.report(0)

        let file = job.workFolder.appendingPathComponent("\(job.stem).gif")
        guard
            let destination = CGImageDestinationCreateWithURL(
                file as CFURL, UTType.gif.identifier as CFString, offsets.count, nil)
        else { throw ExportError.encoderFailed }
        CGImageDestinationSetProperties(
            destination, [kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]] as CFDictionary)

        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        let tolerance = CMTime(seconds: 0.5 / Double(fps), preferredTimescale: 60_000)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance
        let times = offsets.map { CMTime(seconds: edit.trim.start + $0, preferredTimescale: 60_000) }

        var source: CGImage?
        var first: CGImage?
        var index = 0
        func add(_ decoded: CGImage?) throws {
            if let decoded { source = decoded }
            // Plan P9: an undecodable frame draws the previous source frame at its own time.
            let list = composer.displayList(at: edit.trim.start + offsets[index])
            guard let frame = Self.gifFrame(list, source: source, width: pixelWidth, height: pixelHeight) else {
                throw ExportError.encoderFailed
            }
            if first == nil { first = frame }
            let delay = Double(delays[index]) / 100
            CGImageDestinationAddImage(
                destination, frame,
                [
                    kCGImagePropertyGIFDictionary: [
                        kCGImagePropertyGIFDelayTime: delay, kCGImagePropertyGIFUnclampedDelayTime: delay,
                    ]
                ] as CFDictionary)
            index += 1
            reporter.report(Double(index) / Double(times.count) * 0.98)
        }
        for try await result in generator.images(for: times) {
            try Task.checkCancellation()
            if deadline.isPast() { throw ExportError.timedOut }
            guard index < times.count else { break }
            try add(try? result.image)
        }
        // A sequence that ended early repeats the last frame for the rest.
        while index < times.count {
            try Task.checkCancellation()
            try add(nil)
        }
        try Task.checkCancellation()
        guard CGImageDestinationFinalize(destination) else { throw ExportError.encoderFailed }
        let preview = first.flatMap(PixelBufferImages.preview)
        return ExportOutput(file: file, sidecar: nil, duration: edit.trim.duration, pixelSize: size, preview: preview)
    }

    /// One GIF frame: black, then the list with `source` as `FrameImage.id`, in RGBA8 premultiplied sRGB.
    static func gifFrame(_ list: DisplayList, source: CGImage?, width: Int, height: Int) -> CGImage? {
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB)!,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue)
        else { return nil }
        context.interpolationQuality = .high
        context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        DisplayListExecutor(images: { $0 == FrameImage.id ? source : nil })
            .execute(list, in: context, contextIsFlipped: false)
        return context.makeImage()
    }

    // MARK: Shared

    struct Video: Sendable {
        var size: CGSize
        var codec: FourCharCode?
    }

    /// The first video track's size and codec; anything missing or unreadable → `sourceUnreadable`.
    static func loadVideo(_ asset: AVURLAsset) async throws(ExportError) -> Video {
        do {
            guard try await asset.load(.isReadable),
                let track = try await asset.loadTracks(withMediaType: .video).first
            else { throw ExportError.sourceUnreadable }
            let size = try await track.load(.naturalSize)
            let codec = try await track.load(.formatDescriptions).first.map { CMFormatDescriptionGetMediaSubType($0) }
            guard size.width >= 1, size.height >= 1 else { throw ExportError.sourceUnreadable }
            return Video(size: size, codec: codec)
        } catch {
            throw .sourceUnreadable
        }
    }

    /// The output's first frame at most `CaptureEvent.previewMaxWidth` wide; nil when it can't be read.
    static func previewFrame(of url: URL) async -> PixelBuffer? {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.appliesPreferredTrackTransform = true
        guard let (image, _) = try? await generator.image(at: .zero) else { return nil }
        return PixelBufferImages.preview(image)
    }

    static func fileSize(_ url: URL) -> Int64 {
        Int64((try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0)
    }

    static func contents(of folder: URL) -> Set<String> {
        Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
    }

    /// Removes everything the export added to the work folder.
    static func removeNew(in folder: URL, keeping before: Set<String>) {
        for name in contents(of: folder).subtracting(before) {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    /// The deadline wins over cancellation; cancellation over everything else; an unknown error is the encoder's.
    static func map(_ error: any Error) -> ExportError {
        if let error = error as? ExportError, error == .timedOut { return .timedOut }
        if Task.isCancelled || error is CancellationError { return .cancelled }
        return (error as? ExportError) ?? .encoderFailed
    }

    // MARK: Deadline (X7, plan P5)

    struct Deadline: Sendable {
        let isPast: @Sendable () -> Bool
        /// Returns once the deadline has passed, or when the task is cancelled.
        let wait: @Sendable () async -> Void
    }

    /// Runs `work` against the deadline: when the deadline passes first, `work` is cancelled and `timedOut` thrown.
    static func racing<T: Sendable>(
        _ deadline: Deadline, _ work: @escaping @Sendable () async throws -> T
    ) async throws -> T {
        try await withThrowingTaskGroup(of: T?.self) { group in
            group.addTask { try await work() }
            group.addTask {
                await deadline.wait()
                try Task.checkCancellation()
                return nil
            }
            defer { group.cancelAll() }
            guard let first = try await group.next(), let value = first else { throw ExportError.timedOut }
            return value
        }
    }
}

/// Progress from 0 to 1, never backwards, at most 10 times a second (the final 1 always goes out).
final class ExportProgress: Sendable {
    private let sink: @Sendable (Double) -> Void
    private let state = Mutex<(last: Double, at: ContinuousClock.Instant?)>((-1, nil))

    init(_ sink: @escaping @Sendable (Double) -> Void) { self.sink = sink }

    func report(_ value: Double) {
        let clamped = value.isFinite ? min(max(value, 0), 1) : 0
        let now = ContinuousClock.now
        let send = state.withLock { state -> Bool in
            guard clamped > state.last else { return false }
            if clamped < 1, let at = state.at, now - at < .milliseconds(100) { return false }
            state = (clamped, now)
            return true
        }
        if send { sink(clamped) }
    }
}

extension Clock where Duration == Swift.Duration {
    /// A deadline `seconds` from now on this clock (plan P5). A member, so an `any Clock<Duration>` calls it
    /// without opening the existential.
    func exportDeadline(after seconds: Double) -> MediaExporter.Deadline {
        let end = now.advanced(by: .milliseconds(Int64((seconds * 1000).rounded())))
        return MediaExporter.Deadline(
            isPast: { self.now >= end },
            wait: { try? await self.sleep(until: end, tolerance: nil) })
    }
}
