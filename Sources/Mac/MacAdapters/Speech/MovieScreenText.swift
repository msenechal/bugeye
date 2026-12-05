import AVFoundation
import BugeyeCore
import CoreGraphics
import Foundation

/// The words on screen at the keyframes (captions §5.3): each frame decoded with `AVAssetImageGenerator` (± 0.25 s,
/// at most 1920 px wide), converted with `PixelBufferImages`, read with `VisionTextReader`; lines below 0.5 confidence
/// are dropped. Off the main actor, one frame at a time; on cancellation it returns what it has read.
public struct MovieScreenText: ScreenTextSource {
    public static let maxWidth = 1920.0
    public static let minConfidence = 0.5

    private let reader: any TextReader

    public init(reader: any TextReader = VisionTextReader()) {
        self.reader = reader
    }

    @concurrent public func lines(movie: URL, times: [Double]) async -> [String] {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: movie))
        let tolerance = CMTime(seconds: 0.25, preferredTimescale: 600)
        generator.requestedTimeToleranceBefore = tolerance
        generator.requestedTimeToleranceAfter = tolerance
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: Self.maxWidth, height: Self.maxWidth * 8)
        var lines: [String] = []
        for time in times {
            if Task.isCancelled { break }
            guard let frame = try? await generator.image(at: CMTime(seconds: time, preferredTimescale: 600)),
                let buffer = PixelBufferImages.pixelBuffer(frame.image)
            else { continue }
            if Task.isCancelled { break }
            guard let read = try? await reader.recognizeText(in: buffer) else { continue }
            lines += read.filter { $0.confidence >= Self.minConfidence }.map(\.text)
        }
        return lines
    }
}
