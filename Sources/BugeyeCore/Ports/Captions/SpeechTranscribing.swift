import Foundation

// The speech port (Wave 2 contracts A1, §4.4, N5). Created by the contracts PR with this starting shape; owned by the
// captions epic after the merge (N3), which may reshape it with a ruling in its own ledger.

public enum SpeechAvailability: Hashable, Sendable { case ready, needsDownload, unsupported }

public enum SpeechFailure: Error, Hashable, Sendable { case unsupported, downloadFailed, failed(String), cancelled }

/// On-device speech to text, English (B3). Slow: never on the main actor.
public protocol SpeechTranscribing: Sendable {
    func availability() async -> SpeechAvailability
    func transcribe(
        movie: URL, vocabulary: [String], progress: @escaping @Sendable (CaptionStage) -> Void
    ) async throws(SpeechFailure) -> SpeechTranscript
}
