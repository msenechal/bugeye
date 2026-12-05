import AVFoundation
import BugeyeCore
import BugeyeTestSupport
import CoreGraphics
import CoreVideo
import Foundation
import FoundationModels
import Testing

@testable import MacAdapters

/// `SpeechProbe` (contracts N17, captions §7): `SpeechTranscriber` is available and the English model is installed.
/// Never downloads. Forced with `BUGEYE_REQUIRE_SPEECH=1` (N24).
enum SpeechProbe {
    static let reason: Comment =
        "Not run: the English speech model isn't installed or speech isn't available here (hosted runners). Runs in the Mac batch."

    private static let probe = Task { await AppleSpeechTranscriber.availability() == .ready }

    static func shouldRun() async -> Bool {
        await ProbeOverride.speech.shouldRun { await probe.value }
    }
}

/// `OnDeviceModelProbe` (N17): `SystemLanguageModel.default.availability == .available`. Forced with
/// `BUGEYE_REQUIRE_APPLE_INTELLIGENCE=1` (N24).
enum OnDeviceModelProbe {
    static let reason: Comment =
        "Not run: Apple Intelligence isn't available here (hosted runners). Runs in the Mac batch."

    static func shouldRun() async -> Bool {
        await ProbeOverride.appleIntelligence.shouldRun {
            if case .available = SystemLanguageModel.default.availability { return true }
            return false
        }
    }
}

enum SpeechFixtures {
    /// A mono sine tone written as AAC with `AVAssetWriter`.
    static func tone(_ url: URL, seconds: Double, hertz: Double = 1000, sampleRate: Double = 44_100) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .m4a)
        let input = AVAssetWriterInput(
            mediaType: .audio,
            outputSettings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 64_000,
            ])
        input.expectsMediaDataInRealTime = false
        writer.add(input)
        #expect(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        var description = AudioStreamBasicDescription(
            mSampleRate: sampleRate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsFloat | kAudioFormatFlagIsPacked, mBytesPerPacket: 4, mFramesPerPacket: 1,
            mBytesPerFrame: 4, mChannelsPerFrame: 1, mBitsPerChannel: 32, mReserved: 0)
        var format: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(
            allocator: nil, asbd: &description, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil,
            extensions: nil, formatDescriptionOut: &format)
        let formatDescription = try #require(format)
        let total = Int(seconds * sampleRate)
        var written = 0
        while written < total {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            let count = min(4096, total - written)
            let samples = (0..<count).map { Float(sin(2 * .pi * hertz * Double(written + $0) / sampleRate) * 0.5) }
            let bytes = count * 4
            var block: CMBlockBuffer?
            CMBlockBufferCreateWithMemoryBlock(
                allocator: nil, memoryBlock: nil, blockLength: bytes, blockAllocator: nil, customBlockSource: nil,
                offsetToData: 0, dataLength: bytes, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
            let blockBuffer = try #require(block)
            samples.withUnsafeBytes { raw in
                _ = CMBlockBufferReplaceDataBytes(
                    with: raw.baseAddress!, blockBuffer: blockBuffer, offsetIntoDestination: 0, dataLength: bytes)
            }
            var sample: CMSampleBuffer?
            CMAudioSampleBufferCreateReadyWithPacketDescriptions(
                allocator: nil, dataBuffer: blockBuffer, formatDescription: formatDescription, sampleCount: count,
                presentationTimeStamp: CMTime(value: CMTimeValue(written), timescale: CMTimeScale(sampleRate)),
                packetDescriptions: nil, sampleBufferOut: &sample)
            #expect(input.append(try #require(sample)))
            written += count
        }
        input.markAsFinished()
        await writer.finishWriting()
        #expect(writer.status == .completed)
    }

    /// An H.264 movie, no audio, whose every frame is `image`.
    static func movie(_ url: URL, showing image: PixelBuffer, seconds: Int = 2, fps: Int = 10) async throws {
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: image.width, AVVideoHeightKey: image.height,
            ])
        input.expectsMediaDataInRealTime = false
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: input,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: image.width, kCVPixelBufferHeightKey as String: image.height,
            ])
        writer.add(input)
        #expect(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        let cgImage = try #require(PixelBufferImages.cgImage(image))
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        for frame in 0..<(seconds * fps) {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(5)) }
            let pool = try #require(adaptor.pixelBufferPool)
            var buffer: CVPixelBuffer?
            CVPixelBufferPoolCreatePixelBuffer(nil, pool, &buffer)
            let pixels = try #require(buffer)
            CVPixelBufferLockBaseAddress(pixels, [])
            let context = CGContext(
                data: CVPixelBufferGetBaseAddress(pixels), width: image.width, height: image.height,
                bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(pixels), space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
            context?.draw(cgImage, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            CVPixelBufferUnlockBaseAddress(pixels, [])
            #expect(
                adaptor.append(
                    pixels, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: CMTimeScale(fps))))
        }
        input.markAsFinished()
        await writer.finishWriting()
        #expect(writer.status == .completed)
    }
}
