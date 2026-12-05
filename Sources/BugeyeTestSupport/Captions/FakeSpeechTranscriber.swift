import BugeyeCore
import Foundation
import Synchronization

/// Scripted availability, stages and result; records every `transcribe` call (contracts §4.4). Captions-owned.
/// With a gate, `transcribe` waits on it after reporting its stages (a cancelled wait throws `.cancelled`), and
/// `downloadState()` reports `downloadingWhileHeld` meanwhile, as the real shared download does (S20).
/// `downloadModel()` records the call, waits on the same gate, and then ends with `downloadResult`.
public final class FakeSpeechTranscriber: SpeechTranscribing {
    public struct Call: Hashable, Sendable {
        public var movie: URL
        public var vocabulary: [String]
        public init(movie: URL, vocabulary: [String]) {
            self.movie = movie
            self.vocabulary = vocabulary
        }
    }

    private struct State {
        var availability: SpeechAvailability
        var calls: [Call] = []
        var downloads = 0
        var downloadState: SpeechDownloadState = .idle
    }

    private let state: Mutex<State>
    private let result: Result<SpeechTranscript, SpeechFailure>
    private let stages: [CaptionStage]
    private let gate: FakeGate?
    private let downloadingWhileHeld: SpeechDownloadState
    private let downloadResult: Result<Void, SpeechFailure>

    public init(
        availability: SpeechAvailability = .ready,
        result: Result<SpeechTranscript, SpeechFailure> = .success(SpeechTranscript(words: [])),
        stages: [CaptionStage] = [], gate: FakeGate? = nil,
        downloadingWhileHeld: SpeechDownloadState = .downloading(fraction: 0.5),
        downloadResult: Result<Void, SpeechFailure> = .success(())
    ) {
        state = Mutex(State(availability: availability))
        self.result = result
        self.stages = stages
        self.gate = gate
        self.downloadingWhileHeld = downloadingWhileHeld
        self.downloadResult = downloadResult
    }

    public var calls: [Call] { state.withLock { $0.calls } }
    public var downloads: Int { state.withLock { $0.downloads } }

    /// What `availability()` answers from now on.
    public func setAvailability(_ availability: SpeechAvailability) {
        state.withLock { $0.availability = availability }
    }

    public func availability() async -> SpeechAvailability { state.withLock { $0.availability } }

    public func downloadState() async -> SpeechDownloadState { state.withLock { $0.downloadState } }

    public func transcribe(
        movie: URL, vocabulary: [String], progress: @escaping @Sendable (CaptionStage) -> Void
    ) async throws(SpeechFailure) -> SpeechTranscript {
        state.withLock { $0.calls.append(Call(movie: movie, vocabulary: vocabulary)) }
        for stage in stages { progress(stage) }
        if let gate {
            try await hold(gate)
        }
        return try result.get()
    }

    public func downloadModel() async throws(SpeechFailure) {
        state.withLock { $0.downloads += 1 }
        if let gate { try await hold(gate) }
        switch downloadResult {
        case .success:
            state.withLock {
                $0.downloadState = .idle
                $0.availability = .ready
            }
        case .failure(let failure):
            state.withLock { $0.downloadState = .failed }
            throw failure
        }
    }

    private func hold(_ gate: FakeGate) async throws(SpeechFailure) {
        state.withLock { $0.downloadState = downloadingWhileHeld }
        do {
            try await gate.wait()
        } catch {
            state.withLock { $0.downloadState = .idle }
            throw .cancelled
        }
        state.withLock { if $0.downloadState == downloadingWhileHeld { $0.downloadState = .idle } }
    }
}
