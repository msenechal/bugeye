import BugeyeCore

/// How much one cleanup request may hold (S4).
public struct ChunkLimits: Hashable, Sendable {
    public var spans: Int
    public var words: Int

    public init(spans: Int, words: Int) {
        self.spans = spans
        self.words = words
    }

    /// The on-device model's context is 4,096 tokens.
    public static let onDevice = ChunkLimits(spans: 8, words: 120)
    public static let claude = ChunkLimits(spans: 120, words: 1500)
}

/// Splits the draft into chunks of consecutive spans (captions §5.2, S4).
public enum CleanupChunker {
    /// As many consecutive spans as fit both limits; a single span over the word limit is a chunk of its own.
    public static func chunks(_ spans: [CaptionSpan], limits: ChunkLimits) -> [[CaptionSpan]] {
        var chunks: [[CaptionSpan]] = []
        var current: [CaptionSpan] = []
        var words = 0
        for span in spans {
            let count = span.lastWord - span.firstWord + 1
            if !current.isEmpty, current.count + 1 > limits.spans || words + count > limits.words {
                chunks.append(current)
                current = []
                words = 0
            }
            current.append(span)
            words += count
        }
        if !current.isEmpty { chunks.append(current) }
        return chunks
    }

    /// Words of context read on each side of a chunk by the redactor (a spoken card number spans at most 7 words).
    public static let redactionContext = 16

    /// The chunk for spans of `transcript`, its words, the vocabulary given, and the words the redactor flags when it
    /// reads them with `redactionContext` words on each side (final review I1).
    public static func chunk(_ spans: [CaptionSpan], transcript: SpeechTranscript, vocabulary: [String])
        -> CleanupChunk
    {
        let first = spans.first?.firstWord ?? 0
        let last = spans.last?.lastWord ?? -1
        guard first <= last else {
            return CleanupChunk(firstWord: first, words: [], draft: spans, vocabulary: vocabulary)
        }
        let words = transcript.words[first...last].map(\.text)
        let lo = max(0, first - redactionContext)
        let hi = min(transcript.words.count - 1, last + redactionContext)
        let flagged = TranscriptRedactor.flaggedWords(transcript.words[lo...hi].map(\.text))
            .map { $0 + lo }.filter { (first...last).contains($0) }
        return CleanupChunk(
            firstWord: first, words: words, draft: spans, vocabulary: vocabulary, flagged: Set(flagged))
    }
}
