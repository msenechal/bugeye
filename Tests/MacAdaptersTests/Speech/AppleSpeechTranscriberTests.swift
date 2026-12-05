import AVFoundation
import BugeyeCore
import BugeyeTestSupport
import CoreMedia
import Foundation
import Speech
import Testing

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
enum SpeechSynthesis {
    final class Sink: @unchecked Sendable {
        var file: AVAudioFile?
        var markers: [AVSpeechSynthesisMarker] = []
        var sampleRate: Double = 0
        var error: (any Error)?
        var finished = false
    }

    static func write(_ text: String, to url: URL) async throws -> [(String, Double)] {
        let synthesizer = AVSpeechSynthesizer()
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        let sink = Sink()
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            synthesizer.write(utterance) { buffer in
                guard let pcm = buffer as? AVAudioPCMBuffer else { return }
                if pcm.frameLength == 0 {
                    if !sink.finished {
                        sink.finished = true
                        done.resume()
                    }
                    return
                }
                do {
                    if sink.file == nil {
                        sink.sampleRate = pcm.format.sampleRate
                        sink.file = try AVAudioFile(
                            forWriting: url, settings: pcm.format.settings, commonFormat: pcm.format.commonFormat,
                            interleaved: pcm.format.isInterleaved)
                    }
                    try sink.file?.write(from: pcm)
                } catch {
                    sink.error = error
                }
            } toMarkerCallback: { markers in
                sink.markers += markers
            }
        }
        sink.file = nil
        if let error = sink.error { throw error }
        let ns = text as NSString
        return sink.markers.filter { $0.mark == .word }.map { marker in
            let word = ns.substring(with: marker.textRange).lowercased().filter(\.isLetter)
            return (word, Double(marker.byteSampleOffset) / max(sink.sampleRate, 1))
        }
    }
}
