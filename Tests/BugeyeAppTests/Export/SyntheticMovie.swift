import AVFoundation
import BugeyeCore
import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation

@testable import BugeyeApp

/// Writes test movies with `AVAssetWriter` (export §6, §7): four coloured quadrants and a frame counter bar, or a
/// solid grey; optionally a 1 kHz tone. Tagged BT.709 like a Wave 1 recording. Single-threaded: it appends only when
/// an input is ready, only buffers from the adaptor's own pool or audio buffers on its own format, in time order
/// (Wave 1's converter lessons).
enum SyntheticMovie {
    enum Codec: String, Sendable {
        case h264 = "H.264"
        case hevc = "HEVC"

        var type: AVVideoCodecType { self == .h264 ? .h264 : .hevc }
    }

    enum Content: Sendable {
        /// Red top-left, green top-right, blue bottom-left, yellow bottom-right; the bottom eighth is the counter
        /// bar: 8 cells, the frame index in binary, most significant bit first, white = 1.
        case quadrants
        /// Every pixel the same grey level.
        case solid(UInt8)
    }

    struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    /// The quadrant colours, top-left, top-right, bottom-left, bottom-right (8-bit, drawn as BT.709 values).
    static let quadrantColors: [RGBA8] = [
        RGBA8(red: 220, green: 40, blue: 40), RGBA8(red: 40, green: 200, blue: 60),
        RGBA8(red: 40, green: 60, blue: 220), RGBA8(red: 230, green: 210, blue: 40),
    ]
    static let barCells = 8
    static let sampleRate = 48_000
    static let audioChunk = 1024

    /// Writes the movie and returns `url`. `frames = round(duration × fps)`.
    @discardableResult
    static func write(
        to url: URL, width: Int, height: Int, duration: Double, fps: Int = 30, codec: Codec = .h264,
        content: Content = .quadrants, tone: Bool = false
    ) async throws -> URL {
        try? FileManager.default.removeItem(at: url)
        let writer = try AVAssetWriter(outputURL: url, fileType: url.pathExtension == "mp4" ? .mp4 : .mov)
        let video = AVAssetWriterInput(
            mediaType: .video,
            outputSettings: [
                AVVideoCodecKey: codec.type,
                AVVideoWidthKey: width,
                AVVideoHeightKey: height,
                AVVideoColorPropertiesKey: [
                    AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                    AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
                ],
            ])
        video.expectsMediaDataInRealTime = false
        guard writer.canAdd(video) else { throw Failure("video input refused") }
        writer.add(video)
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(
            assetWriterInput: video,
            sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width,
                kCVPixelBufferHeightKey as String: height,
            ])

        var audio: (input: AVAssetWriterInput, format: CMAudioFormatDescription)?
        if tone {
            let format = try audioFormat()
            let input = AVAssetWriterInput(
                mediaType: .audio,
                outputSettings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: 1,
                    AVEncoderBitRateKey: 64_000,
                ], sourceFormatHint: format)
            input.expectsMediaDataInRealTime = false
            guard writer.canAdd(input) else { throw Failure("audio input refused") }
            writer.add(input)
            audio = (input, format)
        }

        guard writer.startWriting() else {
            throw Failure(writer.error?.localizedDescription ?? "the writer didn't start")
        }
        writer.startSession(atSourceTime: .zero)

        do {
            let frames = max(1, Int((duration * Double(fps)).rounded()))
            let chunks = audio == nil ? 0 : Int((duration * Double(sampleRate) / Double(audioChunk)).rounded(.up))
            var frame = 0
            var chunk = 0
            var lastProgress = ContinuousClock.now
            // Earliest first, but whichever input is ready when the earlier one isn't: the writer can hold one input
            // until the other catches up past the encoder's lookahead (macos run 47529057962).
            while frame < frames || chunk < chunks {
                guard writer.status == .writing else {
                    throw Failure(writer.error?.localizedDescription ?? "the writer stopped")
                }
                let videoTime = frame < frames ? Double(frame) / Double(fps) : .infinity
                let audioTime = chunk < chunks ? Double(chunk * audioChunk) / Double(sampleRate) : .infinity
                let videoReady = frame < frames && video.isReadyForMoreMediaData
                let audioReady = chunk < chunks && (audio?.input.isReadyForMoreMediaData ?? false)
                if videoReady && (videoTime <= audioTime || !audioReady) {
                    guard let pool = adaptor.pixelBufferPool else { throw Failure("no pixel buffer pool") }
                    var buffer: CVPixelBuffer?
                    guard CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &buffer) == kCVReturnSuccess,
                        let buffer
                    else { throw Failure("no pixel buffer") }
                    guard draw(content, frame: frame, into: buffer) else {
                        throw Failure("couldn't draw frame \(frame)")
                    }
                    guard
                        adaptor.append(buffer, withPresentationTime: CMTime(value: Int64(frame), timescale: Int32(fps)))
                    else { throw Failure(writer.error?.localizedDescription ?? "frame \(frame) refused") }
                    frame += 1
                    // An input with nothing left is finished at once, or the writer holds the other one for it
                    // (macos run 47529540880: video stalled at frame 83 of 90 after the last audio chunk).
                    if frame == frames { video.markAsFinished() }
                    lastProgress = ContinuousClock.now
                } else if audioReady, let audio {
                    let sample = try toneSample(chunk: chunk, format: audio.format)
                    guard audio.input.append(sample) else {
                        throw Failure(writer.error?.localizedDescription ?? "audio \(chunk) refused")
                    }
                    chunk += 1
                    if chunk == chunks { audio.input.markAsFinished() }
                    lastProgress = ContinuousClock.now
                } else {
                    guard ContinuousClock.now - lastProgress < .seconds(10) else {
                        throw Failure("no input was ready within 10 s (frame \(frame), audio \(chunk))")
                    }
                    try await Task.sleep(for: .milliseconds(2))
                }
            }
        } catch {
            // One thread uses the writer, so nothing is inside it now (Wave 1's converter lesson).
            writer.cancelWriting()
            throw error
        }
        await writer.finishWriting()
        guard writer.status == .completed else {
            throw Failure(writer.error?.localizedDescription ?? "the writer didn't finish")
        }
        return url
    }

    /// The colour of a quadrant (0 top-left … 3 bottom-right).
    static func quadrant(_ index: Int) -> RGBA8 { quadrantColors[index] }

    /// Height of the counter bar for a frame height.
    static func barHeight(_ height: Int) -> Int { height / 8 }

    /// Reads the counter bar of a decoded frame: the centre of each cell, white above mid-grey = 1.
    static func counter(in frame: PixelBuffer) -> Int {
        let y = frame.height - barHeight(frame.height) / 2
        var value = 0
        for cell in 0..<barCells {
            let x = (2 * cell + 1) * frame.width / (2 * barCells)
            let pixel = frame.pixel(x: x, y: y) ?? RGBA8(red: 0, green: 0, blue: 0)
            let bright = (Int(pixel.red) + Int(pixel.green) + Int(pixel.blue)) / 3 > 128
            value = value << 1 | (bright ? 1 : 0)
        }
        return value
    }

    private static func draw(_ content: Content, frame: Int, into buffer: CVPixelBuffer) -> Bool {
        FrameSourceImages.withContext(buffer) { context -> Bool in
            let width = context.width
            let height = context.height
            func fill(_ color: RGBA8, _ rect: CGRect) {
                context.setFillColor(
                    CGColor(
                        colorSpace: FrameSourceImages.colorSpace,
                        components: [
                            CGFloat(color.red) / 255, CGFloat(color.green) / 255, CGFloat(color.blue) / 255, 1,
                        ])!)
                context.fill(rect)
            }
            switch content {
            case .solid(let level):
                fill(RGBA8(red: level, green: level, blue: level), CGRect(x: 0, y: 0, width: width, height: height))
            case .quadrants:
                // Core Graphics is y up: the top half is y ≥ height / 2.
                let halfW = width / 2
                let halfH = height / 2
                fill(quadrantColors[0], CGRect(x: 0, y: halfH, width: halfW, height: height - halfH))
                fill(quadrantColors[1], CGRect(x: halfW, y: halfH, width: width - halfW, height: height - halfH))
                fill(quadrantColors[2], CGRect(x: 0, y: 0, width: halfW, height: halfH))
                fill(quadrantColors[3], CGRect(x: halfW, y: 0, width: width - halfW, height: halfH))
                let bar = barHeight(height)
                for cell in 0..<barCells {
                    let bit = (frame >> (barCells - 1 - cell)) & 1
                    let x0 = cell * width / barCells
                    let x1 = (cell + 1) * width / barCells
                    let level: UInt8 = bit == 1 ? 255 : 0
                    fill(RGBA8(red: level, green: level, blue: level), CGRect(x: x0, y: 0, width: x1 - x0, height: bar))
                }
            }
            return true
        } ?? false
    }

    private static func audioFormat() throws -> CMAudioFormatDescription {
        var description = AudioStreamBasicDescription(
            mSampleRate: Double(sampleRate), mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kLinearPCMFormatFlagIsSignedInteger | kLinearPCMFormatFlagIsPacked, mBytesPerPacket: 2,
            mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
        var format: CMAudioFormatDescription?
        let status = CMAudioFormatDescriptionCreate(
            allocator: kCFAllocatorDefault, asbd: &description, layoutSize: 0, layout: nil, magicCookieSize: 0,
            magicCookie: nil, extensions: nil, formatDescriptionOut: &format)
        guard status == noErr, let format else { throw Failure("no audio format (\(status))") }
        return format
    }

    /// 1024 samples of a 1 kHz sine at a quarter of full scale.
    private static func toneSample(chunk: Int, format: CMAudioFormatDescription) throws -> CMSampleBuffer {
        let count = audioChunk
        let samples = (0..<count).map { i -> Int16 in
            let n = Double(chunk * count + i)
            return Int16(8000 * sin(2 * Double.pi * 1000 * n / Double(sampleRate)))
        }
        let bytes = count * MemoryLayout<Int16>.size
        var block: CMBlockBuffer?
        guard
            CMBlockBufferCreateWithMemoryBlock(
                allocator: kCFAllocatorDefault, memoryBlock: nil, blockLength: bytes,
                blockAllocator: kCFAllocatorDefault, customBlockSource: nil, offsetToData: 0, dataLength: bytes,
                flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block) == kCMBlockBufferNoErr,
            let block
        else { throw Failure("no block buffer") }
        let copied = samples.withUnsafeBytes { raw in
            CMBlockBufferReplaceDataBytes(
                with: raw.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: bytes)
        }
        guard copied == kCMBlockBufferNoErr else { throw Failure("couldn't fill the block buffer") }
        var sample: CMSampleBuffer?
        let status = CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: kCFAllocatorDefault, dataBuffer: block, formatDescription: format, sampleCount: count,
            presentationTimeStamp: CMTime(value: Int64(chunk * count), timescale: Int32(sampleRate)),
            packetDescriptions: nil, sampleBufferOut: &sample)
        guard status == noErr, let sample, CMSampleBufferIsValid(sample) else { throw Failure("no audio sample") }
        return sample
    }
}
