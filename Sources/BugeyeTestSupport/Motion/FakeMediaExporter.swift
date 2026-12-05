import BugeyeCore
import Foundation
import Synchronization

/// Writes a small `<stem>.mp4` or `<stem>.gif` (and `<stem>.srt` when the job has subtitles) into the work folder,
/// reports progress 0, 0.5, 1, and records every job (contracts §4.6, plan P8). It can be held on a gate (cancelling
/// while held throws `.cancelled` and leaves no file) or scripted to throw.
public final class FakeMediaExporter: MediaExporting {
    private let recorded = Mutex<[ExportJob]>([])
    private let gate: FakeGate?
    private let failure: ExportError?

    public init(gate: FakeGate? = nil, failure: ExportError? = nil) {
        self.gate = gate
        self.failure = failure
    }

    public var jobs: [ExportJob] { recorded.withLock { $0 } }

    public func export(_ job: ExportJob, progress: @escaping @Sendable (Double) -> Void) async throws(ExportError)
        -> ExportOutput
    {
        recorded.withLock { $0.append(job) }
        progress(0)
        if let gate {
            do { try await gate.wait() } catch { throw .cancelled }
        }
        if Task.isCancelled { throw .cancelled }
        if let failure { throw failure }
        progress(0.5)

        let pixelSize: Size2D
        let file: URL
        switch job.format {
        case .mp4:
            pixelSize = job.edit.geometry.pixelSize
            file = job.workFolder.appendingPathComponent("\(job.stem).mp4")
        case .gif(let width, _, _):
            pixelSize = GifPlan.outputSize(source: job.edit.geometry.pixelSize, width: width)
            file = job.workFolder.appendingPathComponent("\(job.stem).gif")
        }
        let sidecar = job.subtitles.map { _ in job.workFolder.appendingPathComponent("\(job.stem).srt") }
        do {
            try Data("fake export".utf8).write(to: file)
            if let sidecar, let subtitles = job.subtitles { try Data(subtitles.utf8).write(to: sidecar) }
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw .encoderFailed
        }
        progress(1)
        return ExportOutput(
            file: file, sidecar: sidecar, duration: job.edit.outputDuration, pixelSize: pixelSize, preview: nil)
    }
}
