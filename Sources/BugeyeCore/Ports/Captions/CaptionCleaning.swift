import Foundation

// The caption cleanup port (captions spec §6, S2, S3). Captions-owned. Two implementations: Claude
// (`ClaudeCaptionCleaner`, AICore) and Apple's on-device model (`OnDeviceCaptionCleaner`, MacAdapters).

/// Whether a cleaner can run now.
public enum CleanerAvailability: Hashable, Sendable {
    case ready
    case unavailable(OnDeviceFallbackReason)
}

/// One chunk of a transcript to clean (S3, S4): its words (numbered from `firstWord`), the motion core's draft split
/// of them, and the on-screen vocabulary the engine may use.
public struct CleanupChunk: Hashable, Sendable {
    /// The global index of `words[0]`.
    public var firstWord: Int
    public var words: [String]
    /// Spans with global word indices, inside `firstWord ..< firstWord + words.count`.
    public var draft: [CaptionSpan]
    public var vocabulary: [String]
    /// Global indices of the chunk's words the redactor flagged when it read them with the words around the chunk
    /// (final review I1: a chunk boundary can cut a secret in two). The Claude cleaner also flags the chunk's own words.
    public var flagged: Set<Int>

    public init(
        firstWord: Int, words: [String], draft: [CaptionSpan], vocabulary: [String], flagged: Set<Int> = []
    ) {
        self.firstWord = firstWord
        self.words = words
        self.draft = draft
        self.vocabulary = vocabulary
        self.flagged = flagged
    }

    /// The global index of the last word.
    public var lastWord: Int { firstWord + words.count - 1 }
}

/// Why a chunk wasn't cleaned (captions §5.2).
public enum CleanupFailure: Error, Hashable, Sendable {
    /// No API key is saved (Claude).
    case missingKey
    /// The client failed (Claude).
    case llm(LLMError)
    /// The answer wasn't valid JSON for the schema, or the validator rejected it.
    case unusable
    /// The on-device model's context window was exceeded.
    case tooLong
    /// The on-device model is rate limited (N25).
    case busy
    /// Any other on-device failure, a timeout included.
    case failed
    case cancelled

    /// The case name only, never associated text (S18): `missingKey`, `http <status>`, `transport`, `decoding`,
    /// `refused`, `truncated`, `unusable`, `tooLong`, `busy`, `failed`, `cancelled`.
    public var logName: String {
        switch self {
        case .missingKey: "missingKey"
        case .llm(.missingKey): "missingKey"
        case .llm(.http(let status, _, _, _)): "http \(status)"
        case .llm(.transport): "transport"
        case .llm(.decoding): "decoding"
        case .llm(.refused): "refused"
        case .llm(.truncated): "truncated"
        case .unusable: "unusable"
        case .tooLong: "tooLong"
        case .busy: "busy"
        case .failed: "failed"
        case .cancelled: "cancelled"
        }
    }
}

/// Cleans one chunk of captions: punctuation, filler, product names (S3). Returns spans with global word indices.
/// Slow: never on the main actor.
public protocol CaptionCleaning: Sendable {
    func availability() async -> CleanerAvailability
    func clean(_ chunk: CleanupChunk) async throws(CleanupFailure) -> [CaptionSpan]
}
