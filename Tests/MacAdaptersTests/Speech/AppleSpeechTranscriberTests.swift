import AVFoundation
import BugeyeCore
import BugeyeTestSupport
import CoreMedia
import Foundation
import Speech
import Testing
import os

@testable import MacAdapters

@Suite struct AppleSpeechTranscriberTests {
    /// Prints what this SDK and machine answer, for the ledger (captions S13, S24). Never fails on the answer.
    @Test func reportsTheSDKsAnswers() async {
        let availability = await AppleSpeechTranscriber.availability()
        let transcriber = AppleSpeechTranscriber.makeTranscriber(Locale(identifier: "en-US"))
        let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber])
        print(
            "captions-sdk: SpeechTranscriber.isAvailable=\(SpeechTranscriber.isAvailable) availability=\(availability) bestFormat=\(String(describing: format))"
        )
        #expect(await AppleSpeechTranscriber().downloadState() == .idle)
    }

    @Test func runsOfAHandBuiltResultBecomeWords() {
        var open = AttributedString("Open")
        open.audioTimeRange = CMTimeRange(
            start: CMTime(seconds: 0.5, preferredTimescale: 600), end: CMTime(seconds: 0.9, preferredTimescale: 600))
        open.transcriptionConfidence = 0.8
        var rest = AttributedString(" the settings")
        rest.audioTimeRange = CMTimeRange(
            start: CMTime(seconds: 1, preferredTimescale: 600), end: CMTime(seconds: 2.2, preferredTimescale: 600))
        let comma = AttributedString(",")
        let runs = AppleSpeechTranscriber.runs(open + rest + comma)
        #expect(runs.count == 3)
        #expect(runs.first == SpeechRun(text: "Open", range: MediaRange(start: 0.5, end: 0.9), confidence: 0.8))
        let words = SpeechWords.words(from: runs)
        #expect(words.map(\.text) == ["Open", "the", "settings,"])
        #expect(abs((words.dropFirst().first?.range.start ?? 0) - 1) < 1e-6)
    }

    /// S22: "Open the settings and click save", synthesised; each recognised word starts within 0.3 s of the
    /// synthesizer's own marker for it.
    @Test(.enabled(SpeechProbe.reason) { await SpeechProbe.shouldRun() })
    func transcribesSynthesisedSpeechWithWordTimes() async throws {
        let dir = try TempDirectory()
        defer { dir.remove() }
        let url = dir.file("speech.caf")
        let markers = try await SpeechSynthesis.write("Open the settings and click save", to: url)
        #expect(markers.count >= 6)
        let transcript = try await AppleSpeechTranscriber().transcribe(movie: url, vocabulary: []) { _ in }
        let normal = transcript.words.map { $0.text.lowercased().filter(\.isLetter) }
        for expected in ["open", "settings", "save"] {
            #expect(normal.contains(expected), "\(normal)")
        }
        let starts = transcript.words.map(\.range.start)
        #expect(starts == starts.sorted())
        for (word, reference) in markers {
            guard let index = normal.firstIndex(of: word) else { continue }
            #expect(abs(transcript.words[index].range.start - reference) <= 0.3, "\(word)")
        }
    }

    /// S24: records whether a vocabulary changes how a rare name is spelt. Never fails on the answer.
    @Test(.enabled(SpeechProbe.reason) { await SpeechProbe.shouldRun() })
    func recordsWhetherVocabularyChangesSpelling() async throws {
        let dir = try TempDirectory()
        defer { dir.remove() }
        let url = dir.file("name.caf")
        _ = try await SpeechSynthesis.write("Open Neo4j in the browser", to: url)
        let without = try await AppleSpeechTranscriber().transcribe(movie: url, vocabulary: []) { _ in }
        let with = try await AppleSpeechTranscriber().transcribe(movie: url, vocabulary: ["Neo4j"]) { _ in }
        print("captions-sdk: vocabulary without=\(without.words.map(\.text)) with=\(with.words.map(\.text))")
    }
}

/// Writes synthesised speech to a file and returns each word's start from the synthesizer's word markers (S22).
/// Final review of #48, I6/I7: the synthesizer is kept alive for the whole write, the sink is locked, the wait has a
/// 30 s limit, and the marker unit is checked against the file's length.
enum SpeechSynthesis {
    struct NoMarkers: Error {}
    struct TimedOut: Error {}

    final class Sink: Sendable {
        struct State {
            var file: AVAudioFile?
            var markers: [AVSpeechSynthesisMarker] = []
            var sampleRate: Double = 0
            var bytesPerFrame: Double = 1
            var frames: Double = 0
            var error: (any Error)?
            var continuation: CheckedContinuation<Void, Never>?
            var finished = false
        }
        let state = OSAllocatedUnfairLock<State>(uncheckedState: State())

        func finish() {
            let continuation: CheckedContinuation<Void, Never>? = state.withLockUnchecked { state in
                guard !state.finished else { return nil }
                state.finished = true
                defer { state.continuation = nil }
                return state.continuation
            }
            continuation?.resume()
        }
    }

    static func write(_ text: String, to url: URL) async throws -> [(String, Double)] {
        let synthesizer = AVSpeechSynthesizer()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        let sink = Sink()
        let timer = Task {
            try await Task.sleep(for: .seconds(30))
            sink.state.withLockUnchecked { $0.error = $0.error ?? TimedOut() }
            sink.finish()
        }
        await withExtendedLifetime(synthesizer) {
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                let already = sink.state.withLockUnchecked { state -> Bool in
                    state.continuation = done
                    return state.finished
                }
                if already { done.resume() }
                synthesizer.write(utterance) { buffer in
                    guard let pcm = buffer as? AVAudioPCMBuffer else { return }
                    if pcm.frameLength == 0 { return sink.finish() }
                    sink.state.withLockUnchecked { state in
                        do {
                            if state.file == nil {
                                state.sampleRate = pcm.format.sampleRate
                                state.bytesPerFrame = Double(pcm.format.streamDescription.pointee.mBytesPerFrame)
                                state.file = try AVAudioFile(
                                    forWriting: url, settings: pcm.format.settings,
                                    commonFormat: pcm.format.commonFormat, interleaved: pcm.format.isInterleaved)
                            }
                            try state.file?.write(from: pcm)
                            state.frames += Double(pcm.frameLength)
                        } catch {
                            state.error = error
                        }
                    }
                } toMarkerCallback: { markers in
                    sink.state.withLockUnchecked { $0.markers += markers }
                }
            }
        }
        timer.cancel()
        let state = sink.state.withLockUnchecked { state -> Sink.State in
            state.file = nil
            return state
        }
        if let error = state.error { throw error }
        let words = state.markers.filter { $0.mark == .word }
        guard !words.isEmpty, state.sampleRate > 0 else { throw NoMarkers() }
        // `byteSampleOffset` is documented as a byte offset; take it as samples only if that keeps every marker
        // inside the file, else as bytes.
        let duration = state.frames / state.sampleRate
        let asSamples = words.allSatisfy { Double($0.byteSampleOffset) / state.sampleRate <= duration + 0.05 }
        let divisor = asSamples ? state.sampleRate : state.sampleRate * max(state.bytesPerFrame, 1)
        let ns = text as NSString
        return words.map { marker in
            let word = ns.substring(with: marker.textRange).lowercased().filter(\.isLetter)
            return (word, Double(marker.byteSampleOffset) / divisor)
        }
    }
}
