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

    /// The chunk for spans of `transcript`, its words and the vocabulary given.
    public static func chunk(_ spans: [CaptionSpan], transcript: SpeechTranscript, vocabulary: [String])
        -> CleanupChunk
    {
        let first = spans.first?.firstWord ?? 0
        let last = spans.last?.lastWord ?? -1
        let words = first <= last ? transcript.words[first...last].map(\.text) : []
        return CleanupChunk(firstWord: first, words: words, draft: spans, vocabulary: vocabulary)
    }
}
