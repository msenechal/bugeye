@preconcurrency import AVFoundation
import BugeyeCore
import CoreMedia
import Foundation

/// Builds the custom video composition (export §5.1) for the preview and the MP4 export.
enum CompositionBuilder {
    /// One `ComposerInstruction` over the whole asset and its first video track; frame duration from the track's
    /// nominal frame rate (30 when unknown); render size `composer.outputSize`; BT.709 colour (X3). No video track,
    /// or an asset that can't be loaded → `sourceUnreadable`. Runs off the main actor.
    static func videoComposition(
        asset: AVAsset, composer: any FrameComposing, observer: (@Sendable (FrameCompositor.Event) -> Void)? = nil,
        isPreview: Bool = false
    ) async throws(ExportError) -> AVVideoComposition {
        let track: AVAssetTrack
        let duration: CMTime
        let frameRate: Float
        let videoEnd: Double
        do {
            guard let first = try await asset.loadTracks(withMediaType: .video).first else {
                throw ExportError.sourceUnreadable
            }
            track = first
            duration = try await asset.load(.duration)
            frameRate = try await first.load(.nominalFrameRate)
            videoEnd = try await first.load(.timeRange).end.seconds
        } catch {
            throw .sourceUnreadable
        }
        guard duration.isValid, duration.seconds > 0, composer.outputSize.width >= 1, composer.outputSize.height >= 1
        else { throw .sourceUnreadable }

        let composition = AVMutableVideoComposition()
        composition.customVideoCompositorClass = FrameCompositor.self
        composition.frameDuration = CMTime(value: 1, timescale: frameTimescale(frameRate))
        composition.renderSize = CGSize(width: composer.outputSize.width, height: composer.outputSize.height)
        composition.instructions = [
            ComposerInstruction(
                timeRange: CMTimeRange(start: .zero, duration: duration), sourceTrackID: track.trackID,
                composer: composer, observer: observer, isPreview: isPreview,
                videoEnd: videoEnd.isFinite ? videoEnd : .infinity)
        ]
        composition.colorPrimaries = AVVideoColorPrimaries_ITU_R_709_2
        composition.colorTransferFunction = AVVideoTransferFunction_ITU_R_709_2
        composition.colorYCbCrMatrix = AVVideoYCbCrMatrix_ITU_R_709_2
        return composition
    }

    /// The nominal rate rounded to whole frames per second; 30 when unknown or below 1.
    static func frameTimescale(_ frameRate: Float) -> CMTimeScale {
        guard frameRate.isFinite, frameRate >= 1 else { return 30 }
        return CMTimeScale(frameRate.rounded())
    }
}
