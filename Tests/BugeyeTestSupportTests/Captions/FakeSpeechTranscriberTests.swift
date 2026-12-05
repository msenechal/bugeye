import BugeyeCore
import BugeyeTestSupport
import Foundation
import Synchronization
import Testing

@Suite struct FakeSpeechTranscriberTests {
    let movie = URL(fileURLWithPath: "/tmp/movie.mp4")
    let transcript = SpeechTranscript(words: [SpokenWord(text: "Save", range: MediaRange(start: 0, end: 0.4))])

    @Test func answersItsScriptedAvailabilityAndTranscript() async throws {
        let fake = FakeSpeechTranscriber(
            availability: .needsDownload, result: .success(transcript),
            stages: [.downloadingModel(fraction: nil), .transcribing(fraction: 1)])
        #expect(await fake.availability() == .needsDownload)
        let seen = Mutex<[CaptionStage]>([])
        let result = try await fake.transcribe(movie: movie, vocabulary: ["Keynote"]) { stage in
            seen.withLock { $0.append(stage) }
        }
        #expect(result == transcript)
        #expect(seen.withLock { $0 } == [.downloadingModel(fraction: nil), .transcribing(fraction: 1)])
        #expect(fake.calls == [FakeSpeechTranscriber.Call(movie: movie, vocabulary: ["Keynote"])])
    }

    @Test func throwsItsScriptedFailure() async {
        let fake = FakeSpeechTranscriber(result: .failure(.downloadFailed))
        #expect(await fake.availability() == .ready)
        await #expect(throws: SpeechFailure.downloadFailed) {
            try await fake.transcribe(movie: movie, vocabulary: []) { _ in }
        }
        #expect(fake.calls.count == 1)
    }

    @Test func defaultsToAnEmptyTranscript() async throws {
        let result = try await FakeSpeechTranscriber().transcribe(movie: movie, vocabulary: []) { _ in }
        #expect(result == SpeechTranscript(words: []))
    }
}

@Suite struct FakeSpeechTranscriberDownloadTests {
    @Test func aHeldTranscriptionShowsTheSharedDownloadUntilReleased() async throws {
        let gate = FakeGate()
        let fake = FakeSpeechTranscriber(availability: .needsDownload, gate: gate)
        let task = Task { try await fake.transcribe(movie: URL(fileURLWithPath: "/m.mov"), vocabulary: []) { _ in } }
        while gate.waiting == 0 { await Task.yield() }
        #expect(await fake.downloadState() == .downloading(fraction: 0.5))
        gate.open()
        _ = try await task.value
        #expect(await fake.downloadState() == .idle)
    }

    @Test func downloadModelSucceedsOrFailsAsScripted() async throws {
        let fake = FakeSpeechTranscriber(availability: .needsDownload)
        try await fake.downloadModel()
        #expect(await fake.availability() == .ready)
        #expect(fake.downloads == 1)
        let failing = FakeSpeechTranscriber(availability: .needsDownload, downloadResult: .failure(.downloadFailed))
        await #expect(throws: SpeechFailure.downloadFailed) { try await failing.downloadModel() }
        #expect(await failing.downloadState() == .failed)
        #expect(await failing.availability() == .needsDownload)
    }

    @Test func aCancelledHoldThrowsCancelled() async {
        let gate = FakeGate()
        let fake = FakeSpeechTranscriber(gate: gate)
        let task = Task { () async -> SpeechFailure? in
            do {
                _ = try await fake.transcribe(movie: URL(fileURLWithPath: "/m.mov"), vocabulary: []) { _ in }
                return nil
            } catch { return error as? SpeechFailure }
        }
        while gate.waiting == 0 { await Task.yield() }
        task.cancel()
        #expect(await task.value == .cancelled)
    }
}
