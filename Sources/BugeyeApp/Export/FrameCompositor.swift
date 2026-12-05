@preconcurrency import AVFoundation
import BugeyeCore
import CoreGraphics
import CoreVideo
import Foundation
import MacAdapters
import Synchronization

/// The one custom compositor for the preview and the MP4 export (export X1, §5.1): each source frame becomes a
/// `CGImage`, the instruction's composer gives the frame's display list, and `DisplayListExecutor` draws it into the
/// output buffer. Every request is finished exactly once, on the compositor's own serial queue, never on the main
/// actor.
final class FrameCompositor: NSObject, AVVideoCompositing, @unchecked Sendable {
    /// What happened to one request (plan P6).
    enum Event: Hashable, Sendable { case started, finished, failed, cancelled }

    enum Failure: Error, LocalizedError {
        case noInstruction, noSourceFrame, noOutputBuffer, drawFailed

        var errorDescription: String? {
            switch self {
            case .noInstruction: "The composition has no composer instruction."
            case .noSourceFrame: "The source frame is missing."
            case .noOutputBuffer: "No output buffer."
            case .drawFailed: "The frame couldn't be drawn."
            }
        }
    }

    private let queue = DispatchQueue(label: "dev.msenechal.bugeye.export.compositor", qos: .userInitiated)
    /// Raised by `cancelAllPendingVideoCompositionRequests`: a request queued under an older generation is
    /// finished as cancelled.
    private let generation = Mutex(0)
    private let composed = Mutex(0)
    /// The last source frame drawn: a composition frame past the video's end (audio a few milliseconds longer,
    /// PR #42 final review I1) draws it again instead of failing the request.
    private let lastSource = Mutex<CGImage?>(nil)

    var sourcePixelBufferAttributes: [String: any Sendable]? { FrameSourceImages.bgraAttributes }

    var requiredPixelBufferAttributesForRenderContext: [String: any Sendable] { FrameSourceImages.bgraAttributes }

    func renderContextChanged(_ newRenderContext: AVVideoCompositionRenderContext) {}

    func startRequest(_ asyncVideoCompositionRequest: AVAsynchronousVideoCompositionRequest) {
        let instruction = asyncVideoCompositionRequest.videoCompositionInstruction as? ComposerInstruction
        instruction?.observer?(.started)
        let ticket = generation.withLock { $0 }
        let box = UncheckedBox(asyncVideoCompositionRequest)
        queue.async { [self] in
            let request = box.value
            guard generation.withLock({ $0 }) == ticket else {
                request.finishCancelledRequest()
                instruction?.observer?(.cancelled)
                return
            }
            do {
                try render(request, instruction: instruction)
                instruction?.observer?(.finished)
            } catch {
                request.finish(with: error)
                instruction?.observer?(.failed)
            }
        }
    }

    func cancelAllPendingVideoCompositionRequests() {
        generation.withLock { $0 += 1 }
    }

    /// Draws and finishes one request; throws (without finishing) when anything is missing.
    private func render(_ request: AVAsynchronousVideoCompositionRequest, instruction: ComposerInstruction?) throws {
        guard let instruction else { throw Failure.noInstruction }
        guard let output = request.renderContext.newPixelBuffer() else { throw Failure.noOutputBuffer }
        let start = ContinuousClock.now
        let image: CGImage
        if let source = request.sourceFrame(byTrackID: instruction.sourceTrackID) {
            guard let decoded = FrameSourceImages.cgImage(source) else { throw Failure.drawFailed }
            image = decoded
            lastSource.withLock { $0 = decoded }
        } else if Self.mayReuseLastFrame(at: request.compositionTime.seconds, videoEnd: instruction.videoEnd),
            let last = lastSource.withLock({ $0 })
        {
            image = last
        } else {
            throw Failure.noSourceFrame
        }
        // Composition time is source time: the trim is the export session's time range, not a composition edit.
        let list = instruction.composer.displayList(at: request.compositionTime.seconds)
        guard Self.compose(source: image, list: list, into: output) else { throw Failure.drawFailed }
        request.finish(withComposedVideoFrame: output)
        if instruction.isPreview {
            let count = composed.withLock { count -> Int in
                count += 1
                return count
            }
            ExportLog.previewFrame(number: count, elapsed: ContinuousClock.now - start)
        }
    }

    /// A request without a source frame may redraw the last one only at or past the video track's end (audio a few
    /// milliseconds longer); a frame missing mid-video fails the request (claude-review on #42).
    static func mayReuseLastFrame(at t: Double, videoEnd: Double) -> Bool {
        t >= videoEnd
    }

    /// The per-frame work (plan P10): clears `buffer` to black and draws `list` into it, with `source` registered
    /// as `FrameImage.id`. A list whose size differs from the buffer's is scaled to fill it. False when the buffer
    /// can't be drawn into.
    static func compose(source: CGImage?, list: DisplayList, into buffer: CVPixelBuffer) -> Bool {
        FrameSourceImages.withContext(buffer) { context -> Bool in
            let width = Double(context.width)
            let height = Double(context.height)
            context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            if list.size.width > 0, list.size.height > 0, list.size.width != width || list.size.height != height {
                context.scaleBy(x: CGFloat(width / list.size.width), y: CGFloat(height / list.size.height))
            }
            DisplayListExecutor(images: { $0 == FrameImage.id ? source : nil })
                .execute(list, in: context, contextIsFlipped: false)
            return true
        } ?? false
    }
}
