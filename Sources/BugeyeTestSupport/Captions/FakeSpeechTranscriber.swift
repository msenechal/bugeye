import BugeyeCore
import Foundation
import Synchronization

/// Scripted availability, stages and result; records every `transcribe` call (contracts §4.4). Captions-owned after
/// the Wave 2 contracts merge.
public final class FakeSpeechTranscriber: SpeechTranscribing {
    public struct Call: Hashable, Sendable {
        public var movie: URL
        public var vocabulary: [String]
        public init(movie: URL, vocabulary: [String]) {
            self.movie = movie
            self.vocabulary = vocabulary
        }
    }

    private let scriptedAvailability: SpeechAvailability
    private let result: Result<SpeechTranscript, SpeechFailure>
    private let stages: [CaptionStage]
    private let recorded = Mutex<[Call]>([])

    public init(
        availability: SpeechAvailability = .ready,
        result: Result<SpeechTranscript, SpeechFailure> = .success(SpeechTranscript(words: [])),
        stages: [CaptionStage] = []
    ) {
        scriptedAvailability = availability
        self.result = result
        self.stages = stages
    }

    public var calls: [Call] { recorded.withLock { $0 } }

    public func availability() async -> SpeechAvailability { scriptedAvailability }

    public func transcribe(
        movie: URL, vocabulary: [String], progress: @escaping @Sendable (CaptionStage) -> Void
    ) async throws(SpeechFailure) -> SpeechTranscript {
        recorded.withLock { $0.append(Call(movie: movie, vocabulary: vocabulary)) }
        for stage in stages { progress(stage) }
        return try result.get()
    }
}
