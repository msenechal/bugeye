import AVFoundation
import BugeyeCore
import CoreMedia
import Foundation

/// Reads a movie's first audio track as `AVAudioPCMBuffer`s in a fixed linear-PCM format (captions §5.4, S11, S24).
/// `AVAssetReader` decodes straight into the target format (sample rate, channels, sample type, interleaving), and
/// each `CMSampleBuffer` is copied into a buffer of that format. Synchronous and slow: call it off the main actor.
public enum MovieAudioReader {
    public struct ReadError: Error, Hashable {
        public var reason: String
    }

    /// Whether the movie has an audio track.
    public static func hasAudio(_ movie: URL) async -> Bool {
        let tracks = try? await AVURLAsset(url: movie).loadTracks(withMediaType: .audio)
        return !(tracks ?? []).isEmpty
    }

    /// The output settings that make `AVAssetReader` decode into `format`.
    public static func outputSettings(for format: AVAudioFormat) -> [String: Any] {
        let (bits, isFloat): (Int, Bool) =
            switch format.commonFormat {
            case .pcmFormatFloat32: (32, true)
            case .pcmFormatFloat64: (64, true)
            case .pcmFormatInt16: (16, false)
            case .pcmFormatInt32: (32, false)
            default: (32, true)
            }
        return [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: format.sampleRate,
            AVNumberOfChannelsKey: Int(format.channelCount),
            AVLinearPCMBitDepthKey: bits,
            AVLinearPCMIsFloatKey: isFloat,
            AVLinearPCMIsNonInterleaved: !format.isInterleaved,
            AVLinearPCMIsBigEndianKey: false,
        ]
    }

    /// Calls `each` with every buffer, in order, until the track ends or `shouldStop` says so. Returns false when the
    /// movie has no audio track.
    public static func read(
        _ movie: URL, format: AVAudioFormat, shouldStop: () -> Bool = { Task.isCancelled },
        each: (AVAudioPCMBuffer) -> Void
    ) async throws -> Bool {
        let asset = AVURLAsset(url: movie)
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { return false }
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: outputSettings(for: format))
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw ReadError(reason: "output") }
        reader.add(output)
        guard reader.startReading() else { throw ReadError(reason: "start") }
        defer { if reader.status == .reading { reader.cancelReading() } }
        while !shouldStop(), let sample = output.copyNextSampleBuffer() {
            let frames = CMSampleBufferGetNumSamples(sample)
            guard frames > 0,
                let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames))
            else { continue }
            buffer.frameLength = AVAudioFrameCount(frames)
            let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(
                sample, at: 0, frameCount: Int32(frames), into: buffer.mutableAudioBufferList)
            guard status == noErr else { throw ReadError(reason: "copy \(status)") }
            each(buffer)
        }
        if reader.status == .failed { throw ReadError(reason: "reader") }
        return true
    }
}
