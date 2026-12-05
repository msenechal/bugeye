@preconcurrency import AVFoundation
import BugeyeCore
import CoreMedia
import Foundation

/// The one instruction of a composition (export §5.1): the whole asset, the first video track, and the composer
/// that turns each source frame into the output frame. `FrameCompositor` reads it from each request.
final class ComposerInstruction: NSObject, AVVideoCompositionInstructionProtocol, @unchecked Sendable {
    let timeRange: CMTimeRange
    let enablePostProcessing = false
    let containsTweening = true
    let requiredSourceTrackIDs: [NSValue]?
    let passthroughTrackID: CMPersistentTrackID = kCMPersistentTrackID_Invalid

    /// The source's video track.
    let sourceTrackID: CMPersistentTrackID
    let composer: any FrameComposing
    /// Test seam (plan P6): told what happened to each request. Nil in the app.
    let observer: (@Sendable (FrameCompositor.Event) -> Void)?

    init(
        timeRange: CMTimeRange, sourceTrackID: CMPersistentTrackID, composer: any FrameComposing,
        observer: (@Sendable (FrameCompositor.Event) -> Void)? = nil
    ) {
        self.timeRange = timeRange
        self.sourceTrackID = sourceTrackID
        self.requiredSourceTrackIDs = [NSNumber(value: sourceTrackID)]
        self.composer = composer
        self.observer = observer
        super.init()
    }
}
