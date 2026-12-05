@preconcurrency import AVFoundation
import BugeyeCore
import BugeyeTestSupport
import CoreMedia
import Foundation
import ImageIO
import Synchronization
import Testing

@testable import BugeyeApp

/// Shared pieces of the exporter's tests.
enum ExportFixtures {
    static let stem = "Recording 2026-12-05 at 10.03.12 (edited)"

    /// A document for a synthetic source: the whole source trimmed, no zoom, no captions.
    static func edit(width: Double, height: Double, duration: Double, trim: MediaRange? = nil) -> RecordingEdit {
        var edit = RecordingEdit(
            capture: CaptureID(), duration: duration,
            geometry: VideoGeometry(
                pixelSize: Size2D(width: width, height: height), pointSize: Size2D(width: width, height: height),
                frameRate: 30))
        if let trim { edit.trim = trim }
        return edit
    }

    /// An empty work folder inside `dir`.
    static func workFolder(in dir: TempDirectory) throws -> URL {
        let url = dir.file("work")
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    static func job(
        source: URL, edit: RecordingEdit, format: ExportFormat, work: URL, subtitles: String? = nil,
        composer: @escaping @Sendable (Size2D) -> any FrameComposing = { FakeFrameComposer(outputSize: $0) }
    ) -> ExportJob {
        ExportJob(
            source: source, edit: edit, format: format, workFolder: work, stem: stem, composer: composer,
            subtitles: subtitles)
    }

    static func contents(_ folder: URL) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? []).sorted()
    }

    /// The video track's codec, size and colour primaries.
    static func videoFormat(_ url: URL) async throws -> (codec: FourCharCode, size: CGSize, primaries: String?) {
        let track = try #require(try await AVURLAsset(url: url).loadTracks(withMediaType: .video).first)
        let format = try #require(try await track.load(.formatDescriptions).first)
        let primaries = CMFormatDescriptionGetExtension(
            format, extensionKey: kCMFormatDescriptionExtension_ColorPrimaries)
        return (CMFormatDescriptionGetMediaSubType(format), try await track.load(.naturalSize), primaries as? String)
    }

    /// One GIF's frame count, size, per-frame unclamped delays (seconds) and loop count.
    static func gifInfo(_ url: URL) throws -> (frames: Int, width: Int, height: Int, delays: [Double], loop: Int?) {
        let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
        let count = CGImageSourceGetCount(source)
        let first = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
        let delays = (0..<count).map { index -> Double in
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            return (gif?[kCGImagePropertyGIFUnclampedDelayTime] as? Double)
                ?? (gif?[kCGImagePropertyGIFDelayTime] as? Double) ?? -1
        }
        let file = CGImageSourceCopyProperties(source, nil) as? [CFString: Any]
        let loop = (file?[kCGImagePropertyGIFDictionary] as? [CFString: Any])?[kCGImagePropertyGIFLoopCount] as? Int
        return (count, first.width, first.height, delays, loop)
    }
}

/// Records progress values.
final class ProgressLog: Sendable {
    private let values = Mutex<[Double]>([])
    var all: [Double] { values.withLock { $0 } }
    var report: @Sendable (Double) -> Void { { [self] value in values.withLock { $0.append(value) } } }
}

/// Counts the compositor's request events (plan P6).
final class CompositorEvents: Sendable {
    private let counts = Mutex<[FrameCompositor.Event: Int]>([:])
    var observer: @Sendable (FrameCompositor.Event) -> Void {
        { [self] event in counts.withLock { $0[event, default: 0] += 1 } }
    }
    func count(_ event: FrameCompositor.Event) -> Int { counts.withLock { $0[event, default: 0] } }
    var ended: Int { count(.finished) + count(.failed) + count(.cancelled) }
}

/// A clock an hour further on every time it is read, whose sleeps end at once: any deadline on it has passed by
/// the next check (plan P5).
final class JumpingClock: Clock {
    typealias Duration = Swift.Duration
    typealias Instant = ContinuousClock.Instant
    private let offset = Mutex(Duration.zero)

    var now: Instant {
        let jump = offset.withLock { offset -> Duration in
            offset += .seconds(3600)
            return offset
        }
        return ContinuousClock.now + jump
    }

    var minimumResolution: Duration { .nanoseconds(1) }

    func sleep(until deadline: Instant, tolerance: Duration?) async throws {
        try Task.checkCancellation()
    }
}

/// Lets a closure cancel a task created after it.
final class TaskHandle: Sendable {
    private let task = Mutex<Task<ExportOutput, any Error>?>(nil)
    func set(_ value: Task<ExportOutput, any Error>) { task.withLock { $0 = value } }
    func cancel() { task.withLock { $0 }?.cancel() }
}
