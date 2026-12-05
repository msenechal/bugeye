@preconcurrency import AVFoundation
import BugeyeCore
import BugeyeTestSupport
import CoreVideo
import Foundation
import Testing

@testable import BugeyeApp

/// The per-frame work of `FrameCompositor` (export X1, X3, plan P10) and the composition it is installed by.
@Suite struct CompositorTests {
    private func quadrantBuffer(width: Int, height: Int) throws -> CVPixelBuffer {
        let buffer = try FrameSampling.bgraBuffer(width: width, height: height, fill: SyntheticMovie.quadrant(0))
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let base = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<height {
            for x in 0..<width {
                let color = SyntheticMovie.quadrant((y < height / 2 ? 0 : 2) + (x < width / 2 ? 0 : 1))
                let offset = y * rowBytes + x * 4
                base[offset] = color.blue
                base[offset + 1] = color.green
                base[offset + 2] = color.red
            }
        }
        return buffer
    }

    @Test func aMidGreyFrameIsComposedWithinTwoLevels() throws {
        let grey = RGBA8(red: 128, green: 128, blue: 128)
        let source = try FrameSampling.bgraBuffer(width: 64, height: 64, fill: grey)
        let output = try FrameSampling.bgraBuffer(width: 64, height: 64, fill: RGBA8(red: 255, green: 0, blue: 0))
        let image = try #require(FrameSourceImages.cgImage(source))
        let list = FakeFrameComposer(outputSize: Size2D(width: 64, height: 64)).displayList(at: 0)
        #expect(FrameCompositor.compose(source: image, list: list, into: output))
        for (x, y) in [(0, 0), (63, 0), (32, 32), (0, 63), (63, 63)] {
            let pixel = FrameSampling.pixel(output, x: x, y: y)
            #expect(FrameSampling.isClose(pixel, grey, within: 2), "(\(x), \(y)): \(pixel)")
        }
    }

    @Test func theZoomedTopLeftQuadrantFillsTheFrameEdgeToEdge() throws {
        let source = try quadrantBuffer(width: 64, height: 36)
        let output = try FrameSampling.bgraBuffer(width: 64, height: 36, fill: RGBA8(red: 0, green: 0, blue: 0))
        let image = try #require(FrameSourceImages.cgImage(source))
        let composer = ZoomTopLeftComposer(outputSize: Size2D(width: 64, height: 36))
        #expect(FrameCompositor.compose(source: image, list: composer.displayList(at: 1.5), into: output))
        for (x, y) in [(1, 1), (62, 1), (32, 18), (1, 34), (62, 34)] {
            let pixel = FrameSampling.pixel(output, x: x, y: y)
            #expect(FrameSampling.isClose(pixel, SyntheticMovie.quadrant(0), within: 8), "(\(x), \(y)): \(pixel)")
        }
        // Unzoomed, the four quadrants show.
        #expect(FrameCompositor.compose(source: image, list: composer.displayList(at: 0.5), into: output))
        for (index, (x, y)) in [(8, 4), (56, 4), (8, 30), (56, 30)].enumerated() {
            let pixel = FrameSampling.pixel(output, x: x, y: y)
            #expect(FrameSampling.isClose(pixel, SyntheticMovie.quadrant(index), within: 8), "quadrant \(index)")
        }
    }

    @Test func aListOfAnotherSizeIsScaledToTheBuffer() throws {
        let output = try FrameSampling.bgraBuffer(width: 64, height: 64, fill: RGBA8(red: 0, green: 0, blue: 0))
        let list = SolidComposer(outputSize: Size2D(width: 16, height: 16), color: RGBAColor(red: 0, green: 1, blue: 0))
            .displayList(at: 0)
        #expect(FrameCompositor.compose(source: nil, list: list, into: output))
        #expect(FrameSampling.isGreen(FrameSampling.pixel(output, x: 63, y: 63)))
    }

    @Test func theOutputIsClearedToBlackFirst() throws {
        let output = try FrameSampling.bgraBuffer(width: 32, height: 32, fill: RGBA8(red: 255, green: 255, blue: 255))
        #expect(
            FrameCompositor.compose(
                source: nil, list: DisplayList(size: Size2D(width: 32, height: 32), commands: []),
                into: output))
        #expect(FrameSampling.pixel(output, x: 16, y: 16) == RGBA8(red: 0, green: 0, blue: 0))
    }

    @Test func aBufferThatIsNotBGRAIsRefused() throws {
        var buffer: CVPixelBuffer?
        CVPixelBufferCreate(
            kCFAllocatorDefault, 32, 32, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, nil, &buffer)
        let yuv = try #require(buffer)
        #expect(!FrameCompositor.compose(source: nil, list: DisplayList(size: .zero, commands: []), into: yuv))
    }

    /// The last frame is reused only at or past the video track's end, never for a frame missing mid-video
    /// (claude-review on #42).
    @Test func theLastFrameIsReusedOnlyPastTheVideosEnd() {
        #expect(FrameCompositor.mayReuseLastFrame(at: 3.0, videoEnd: 3.0))
        #expect(FrameCompositor.mayReuseLastFrame(at: 3.004, videoEnd: 3.0))
        #expect(!FrameCompositor.mayReuseLastFrame(at: 1.5, videoEnd: 3.0))
        #expect(!FrameCompositor.mayReuseLastFrame(at: 2.9, videoEnd: 3.0))
    }

    @Test func theFrameDurationComesFromTheNominalRate() {
        #expect(CompositionBuilder.frameTimescale(30) == 30)
        #expect(CompositionBuilder.frameTimescale(59.94) == 60)
        #expect(CompositionBuilder.frameTimescale(0) == 30)
        #expect(CompositionBuilder.frameTimescale(.nan) == 30)
    }

    @Test(.enabled(EncoderProbe.noH264) { await EncoderProbe.shouldRun(.h264) })
    func theCompositionIsBT709AtTheComposersSize() async throws {
        let dir = try TempDirectory()
        defer { dir.remove() }
        let movie = try await SyntheticMovie.write(to: dir.file("source.mov"), width: 640, height: 360, duration: 1)
        let composition = try await CompositionBuilder.videoComposition(
            asset: AVURLAsset(url: movie), composer: FakeFrameComposer(outputSize: Size2D(width: 320, height: 180)))
        #expect(composition.renderSize == CGSize(width: 320, height: 180))
        #expect(composition.frameDuration == CMTime(value: 1, timescale: 30))
        #expect(composition.colorPrimaries == AVVideoColorPrimaries_ITU_R_709_2)
        #expect(composition.colorTransferFunction == AVVideoTransferFunction_ITU_R_709_2)
        #expect(composition.colorYCbCrMatrix == AVVideoYCbCrMatrix_ITU_R_709_2)
        #expect(composition.customVideoCompositorClass == FrameCompositor.self)
        let instruction = try #require(composition.instructions.first as? ComposerInstruction)
        #expect(composition.instructions.count == 1)
        #expect(instruction.timeRange.start == .zero)
        #expect(abs(instruction.timeRange.duration.seconds - 1) < 0.05)
        #expect(!instruction.enablePostProcessing)
        #expect(instruction.containsTweening)
        #expect(instruction.passthroughTrackID == kCMPersistentTrackID_Invalid)
        #expect(instruction.requiredSourceTrackIDs?.count == 1)
    }

    @Test func aTextFileHasNoComposition() async throws {
        let dir = try TempDirectory()
        defer { dir.remove() }
        let text = dir.file("notes.mov")
        try Data("not a movie".utf8).write(to: text)
        await #expect(throws: ExportError.sourceUnreadable) {
            _ = try await CompositionBuilder.videoComposition(
                asset: AVURLAsset(url: text), composer: FakeFrameComposer(outputSize: Size2D(width: 64, height: 64)))
        }
    }

    @Test func theLogLinesAreTheSpecs() {
        #expect(
            ExportLog.startLine(.mp4(captions: .sidecar), size: Size2D(width: 1920, height: 1080), seconds: 12.34)
                == "export mp4 1920x1080 12.3 s captions=sidecar")
        #expect(
            ExportLog.startLine(
                .gif(width: .w480, fps: 15, burnCaptions: true), size: Size2D(width: 480, height: 270), seconds: 2)
                == "export gif 480x270 2.0 s captions=burnedIn")
        #expect(
            ExportLog.startLine(
                .gif(width: .w480, fps: 15, burnCaptions: false), size: Size2D(width: 480, height: 270), seconds: 2)
                == "export gif 480x270 2.0 s captions=off")
        #expect(
            ExportLog.doneLine(elapsed: .milliseconds(2500), outputSeconds: 10) == "exported in 2500 ms (4.0× realtime)"
        )
        #expect(ExportLog.failedLine(.timedOut) == "failed: timedOut")
    }
}
