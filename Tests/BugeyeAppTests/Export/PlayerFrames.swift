@preconcurrency import AVFoundation
import BugeyeCore
import CoreVideo
import Foundation
import QuartzCore

/// Frames of a player item through `AVPlayerItemVideoOutput` (export §7's preview tests). One player per item: an
/// item can't belong to two players.
@MainActor
final class PlayerFrames {
    let item: AVPlayerItem
    let player: AVPlayer
    private let output: AVPlayerItemVideoOutput

    struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    init(_ item: AVPlayerItem) {
        self.item = item
        output = AVPlayerItemVideoOutput(pixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ])
        item.add(output)
        player = AVPlayer(playerItem: item)
        player.isMuted = true
    }

    /// Waits until the item is ready to play (10 s at most).
    func ready() async throws {
        let limit = ContinuousClock.now + .seconds(10)
        while item.status != .readyToPlay {
            if item.status == .failed {
                throw Failure("the item failed: \(item.error?.localizedDescription ?? "no error")")
            }
            guard ContinuousClock.now < limit else { throw Failure("the item wasn't ready within 10 s") }
            try await Task.sleep(for: .milliseconds(20))
        }
    }

    /// Seeks to `seconds` and waits for a frame `accept` takes: first paused, then playing if no frame came within
    /// 3 s (a paused, viewless player may not hand frames out). Returns the last frame seen, accepted or not.
    func frame(at seconds: Double, accept: (CVPixelBuffer) -> Bool) async throws -> CVPixelBuffer? {
        try await ready()
        let time = CMTime(seconds: seconds, preferredTimescale: 600)
        _ = await player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
        var last: CVPixelBuffer?
        let start = ContinuousClock.now
        var playing = false
        defer { player.pause() }
        while ContinuousClock.now - start < .seconds(12) {
            let now = playing ? output.itemTime(forHostTime: CACurrentMediaTime()) : time
            if let buffer = output.copyPixelBuffer(forItemTime: now, itemTimeForDisplay: nil) {
                last = buffer
                if accept(buffer) { return buffer }
            }
            if !playing, ContinuousClock.now - start > .seconds(3) {
                playing = true
                player.play()
            }
            try await Task.sleep(for: .milliseconds(20))
        }
        return last
    }

    /// The centre pixel of a frame.
    static func centre(_ buffer: CVPixelBuffer) -> RGBA8 {
        FrameSampling.pixel(buffer, x: CVPixelBufferGetWidth(buffer) / 2, y: CVPixelBufferGetHeight(buffer) / 2)
    }
}
