import AVFoundation
import BugeyeCore
import BugeyeTestSupport
import Foundation
import Testing

@testable import MacAdapters

/// The audio path (captions S24), with no probe: a 2 s 1 kHz tone gives buffers in a fixed target format.
@Suite struct MovieAudioReaderTests {
    @Test func aTwoSecondToneGivesTwoSecondsOf16kHzMonoFloat() async throws {
        let dir = try TempDirectory()
        defer { dir.remove() }
        let url = dir.file("tone.m4a")
        try await SpeechFixtures.tone(url, seconds: 2)
        let format = try #require(
            AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16_000, channels: 1, interleaved: false))
        var frames = 0
        var largest = 0
        var formatsMatch = true
        let hasAudio = try await MovieAudioReader.read(url, format: format, shouldStop: { false }) { buffer in
            frames += Int(buffer.frameLength)
            largest = max(largest, Int(buffer.frameLength))
            formatsMatch = formatsMatch && buffer.format == format
        }
        #expect(hasAudio)
        #expect(formatsMatch)
        #expect(abs(frames - 32_000) <= max(largest, 1), "\(frames) frames, largest buffer \(largest)")
        #expect(await MovieAudioReader.audio(in: url) == .present)
    }

    @Test func outputSettingsFollowTheFormat() throws {
        let format = try #require(
            AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 48_000, channels: 2, interleaved: true))
        let settings = MovieAudioReader.outputSettings(for: format)
        #expect(settings[AVLinearPCMBitDepthKey] as? Int == 16)
        #expect(settings[AVLinearPCMIsFloatKey] as? Bool == false)
        #expect(settings[AVLinearPCMIsNonInterleaved] as? Bool == false)
        #expect(settings[AVNumberOfChannelsKey] as? Int == 2)
        #expect(settings[AVSampleRateKey] as? Double == 48_000)
    }

    @Test func aMovieWithoutAudioHasNone() async throws {
        let dir = try TempDirectory()
        defer { dir.remove() }
        let url = dir.file("silent.mov")
        let image = try PixelBuffer(width: 64, height: 64, fill: RGBA8(red: 255, green: 255, blue: 255))
        try await SpeechFixtures.movie(url, showing: image, seconds: 1)
        #expect(await MovieAudioReader.audio(in: url) == .none)
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
        let hasAudio = try await MovieAudioReader.read(url, format: format) { _ in }
        #expect(hasAudio == false)
        // A movie without audio is an empty transcript at once, before any download (final review of #48, I2): run
        // wherever speech exists at all, model installed or not.
        if await AppleSpeechTranscriber.availability() != .unsupported {
            let transcript = try await AppleSpeechTranscriber().transcribe(movie: url, vocabulary: []) { _ in }
            #expect(transcript.words.isEmpty)
        }
    }

    /// Final review of #48, I1 and M4: a file the reader can't open is unreadable, not silent, and reading it throws.
    @Test func anUnreadableFileIsNotSilent() async throws {
        let dir = try TempDirectory()
        defer { dir.remove() }
        let url = dir.file("broken.m4a")
        try await SpeechFixtures.tone(url, seconds: 1)
        let data = try Data(contentsOf: url)
        try data.prefix(data.count / 3).write(to: url)
        #expect(await MovieAudioReader.audio(in: url) == .unreadable)
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1))
        await #expect(throws: (any Error).self) { try await MovieAudioReader.read(url, format: format) { _ in } }
        if await AppleSpeechTranscriber.availability() != .unsupported {
            await #expect(throws: SpeechFailure.failed("unreadable")) {
                try await AppleSpeechTranscriber().transcribe(movie: url, vocabulary: []) { _ in }
            }
        }
    }
}
