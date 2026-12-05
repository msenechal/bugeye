@preconcurrency import AVFoundation
import BugeyeCore
import BugeyeTestSupport
import CoreVideo
import Foundation
import RecordingCore
import Testing

@testable import BugeyeApp

/// The timeline window's preview (export §5.2, §7).
@MainActor
@Suite struct PreviewCompositionTests {
    @Test func renderSizeIsTheBudgetsPreviewSize() {
        let source = Size2D(width: 2560, height: 1440)
        let view = Size2D(width: 1000, height: 1000)
        #expect(
            PreviewComposition.renderSize(viewPixels: view, source: source)
                == ExportBudget.previewSize(viewPixels: view, source: source))
        #expect(PreviewComposition.renderSize(viewPixels: view, source: source) == Size2D(width: 1000, height: 562))
    }

    @Test func aTextFileIsUnreadable() async throws {
        let dir = try TempDirectory()
        defer { dir.remove() }
        let text = dir.file("notes.txt")
        try Data("not a movie".utf8).write(to: text)
        await #expect(throws: ExportError.sourceUnreadable) {
            _ = try await PreviewComposition.playerItem(
                source: text, composer: FakeFrameComposer(outputSize: Size2D(width: 64, height: 64)))
        }
    }

    @Test(.enabled(EncoderProbe.noH264) { await EncoderProbe.shouldRun(.h264) })
    func aRedComposerShowsRedThenAnUpdateShowsGreenOnTheSameItem() async throws {
        let dir = try TempDirectory()
        defer { dir.remove() }
        let movie = try await SyntheticMovie.write(to: dir.file("source.mov"), width: 640, height: 360, duration: 3)
        let size = Size2D(width: 320, height: 180)
        let item = try await PreviewComposition.playerItem(
            source: movie, composer: SolidComposer(outputSize: size, color: RGBAColor(red: 1, green: 0, blue: 0)))
        let frames = PlayerFrames(item)
        let red = try #require(
            try await frames.frame(at: 1) { FrameSampling.isRed(PlayerFrames.centre($0)) }, "no frame at 1 s")
        #expect(FrameSampling.isRed(PlayerFrames.centre(red)), "\(PlayerFrames.centre(red))")
        #expect(CVPixelBufferGetWidth(red) == 320 && CVPixelBufferGetHeight(red) == 180)

        try await PreviewComposition.update(
            item, composer: SolidComposer(outputSize: size, color: RGBAColor(red: 0, green: 1, blue: 0)))
        #expect(frames.player.currentItem === item)
        _ = await frames.player.seek(to: CMTime(seconds: 0.5, preferredTimescale: 600))
        let green = try #require(
            try await frames.frame(at: 1) { FrameSampling.isGreen(PlayerFrames.centre($0)) }, "no frame after update")
        #expect(FrameSampling.isGreen(PlayerFrames.centre(green)), "\(PlayerFrames.centre(green))")
    }

    /// Audio a few milliseconds longer than the video (as a mixed recording can be) leaves the composition's last
    /// frame without a source frame: it must still be drawn, and the item must not fail (PR #42 final review I1).
    @Test(.enabled(EncoderProbe.noH264) { await EncoderProbe.shouldRun(.h264) })
    func theTailPastTheLastVideoFrameStillDraws() async throws {
        let dir = try TempDirectory()
        defer { dir.remove() }
        let movie = try await SyntheticMovie.write(
            to: dir.file("tone.mov"), width: 320, height: 180, duration: 1, tone: true)
        let asset = AVURLAsset(url: movie)
        let assetEnd = try await asset.load(.duration).seconds
        let video = try #require(try await asset.loadTracks(withMediaType: .video).first)
        let videoEnd = try await video.load(.timeRange).end.seconds
        #expect(assetEnd > videoEnd, "the tone must outlast the video for this test: \(assetEnd) vs \(videoEnd)")
        let item = try await PreviewComposition.playerItem(
            source: movie,
            composer: SolidComposer(
                outputSize: Size2D(width: 320, height: 180), color: RGBAColor(red: 1, green: 0, blue: 0)))
        let frames = PlayerFrames(item)
        let tail = try await frames.frame(at: (assetEnd + videoEnd) / 2) {
            FrameSampling.isRed(PlayerFrames.centre($0))
        }
        #expect(item.status != .failed, "\(item.error?.localizedDescription ?? "")")
        #expect(tail.map { FrameSampling.isRed(PlayerFrames.centre($0)) } == true)
    }

    /// X3: no colour conversion through the compositor. The same grey frame with and without it, through the same
    /// player output, within 2 levels per channel.
    @Test(.enabled(EncoderProbe.noH264) { await EncoderProbe.shouldRun(.h264) })
    func aMidGreyFrameRoundTripsWithinTwoLevels() async throws {
        let dir = try TempDirectory()
        defer { dir.remove() }
        let movie = try await SyntheticMovie.write(
            to: dir.file("grey.mov"), width: 640, height: 360, duration: 2, content: .solid(128))
        let plain = PlayerFrames(AVPlayerItem(asset: AVURLAsset(url: movie)))
        let reference = try #require(try await plain.frame(at: 1) { _ in true }, "no plain frame")
        let composed = try await PreviewComposition.playerItem(
            source: movie, composer: FakeFrameComposer(outputSize: Size2D(width: 640, height: 360)))
        let frames = PlayerFrames(composed)
        let frame = try #require(try await frames.frame(at: 1) { _ in true }, "no composed frame")
        let expected = PlayerFrames.centre(reference)
        let actual = PlayerFrames.centre(frame)
        #expect(FrameSampling.isClose(actual, expected, within: 2), "composed \(actual), plain \(expected)")
    }
}
