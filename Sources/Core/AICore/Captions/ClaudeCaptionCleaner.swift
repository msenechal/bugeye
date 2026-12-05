import BugeyeCore
import Foundation

/// Cleans a chunk with Claude (captions §5.5, S5, S7): one non-streaming structured-output request through the shell's
/// `LLMClient`, after redaction. Never sends audio, typed text or secure-field content: it only ever has transcript
/// words and the `forClaude` vocabulary, and redacts both.
public struct ClaudeCaptionCleaner: CaptionCleaning {
    public static let maxTokens = 16000
    public static let timeout: TimeInterval = 120

    private let client: any LLMClient
    private let model: @Sendable () async -> String

    /// `model` reads `ai.model` at each request (S5).
    public init(client: any LLMClient, model: @escaping @Sendable () async -> String) {
        self.client = client
        self.model = model
    }

    /// Claude is always "available": a missing key or no network shows up as the request's failure (§5.2).
    public func availability() async -> CleanerAvailability { .ready }

    /// The request for a chunk, after redaction (S7): flagged words and draft words become `[redacted]`, flagged
    /// vocabulary terms are left out.
    public func request(for chunk: CleanupChunk) async -> LLMRequest {
        LLMRequest(
            model: await model(), system: CleanupPrompt.system,
            messages: [.user(CleanupPrompt.message(for: Self.redacted(chunk)))], maxTokens: Self.maxTokens,
            effort: .low, timeout: Self.timeout, outputSchema: CleanupPrompt.schema)
    }

    public func clean(_ chunk: CleanupChunk) async throws(CleanupFailure) -> [CaptionSpan] {
        if Task.isCancelled { throw .cancelled }
        let request = await request(for: chunk)
        let response: LLMResponse
        do {
            response = try await client.send(request)
        } catch .missingKey {
            throw .missingKey
        } catch {
            if Task.isCancelled { throw .cancelled }
            throw .llm(error)
        }
        let text: String
        do {
            text = try response.completeText()
        } catch {
            throw .llm(error)
        }
        guard let answer = CleanupPrompt.decode(text) else { throw .unusable }
        let restored = Self.restore(answer, chunk: chunk)
        guard CleanupValidator.isValid(restored, for: chunk) else { throw .unusable }
        return restored
    }

    /// The chunk as sent: words redacted over the joined text (S16), each draft text built from the redacted words,
    /// flagged vocabulary terms dropped.
    public static func redacted(_ chunk: CleanupChunk) -> CleanupChunk {
        let flagged = flags(chunk)
        let words = chunk.words.enumerated().map {
            flagged.contains($0.offset) ? TranscriptRedactor.placeholder : $0.element
        }
        let draft = chunk.draft.map { span -> CaptionSpan in
            let lo = span.firstWord - chunk.firstWord
            let hi = span.lastWord - chunk.firstWord
            // A draft text holding a flagged word is rebuilt from the redacted words; any other, or a span that isn't
            // inside the chunk (claude-review of #38), is redacted by its own text.
            let inside = lo >= 0 && lo <= hi && hi < words.count
            let text =
                inside && (lo...hi).contains(where: flagged.contains)
                ? words[lo...hi].joined(separator: " ") : TranscriptRedactor.redact(span.text)
            return CaptionSpan(firstWord: span.firstWord, lastWord: span.lastWord, text: text)
        }
        let vocabulary = chunk.vocabulary.filter { !TranscriptRedactor.flags($0) }
        return CleanupChunk(firstWord: chunk.firstWord, words: words, draft: draft, vocabulary: vocabulary)
    }

    /// Local indices of the words to redact: those flagged with context around the chunk, and those the redactor
    /// flags in the chunk's own words.
    static func flags(_ chunk: CleanupChunk) -> Set<Int> {
        TranscriptRedactor.flaggedWords(chunk.words)
            .union(chunk.flagged.map { $0 - chunk.firstWord }.filter { chunk.words.indices.contains($0) })
    }

    /// Puts the raw words back where Claude copied `[redacted]` (S7): the k-th placeholder in a caption becomes the
    /// k-th run of flagged words in its span; if the counts differ, the caption is its span's raw words.
    public static func restore(_ spans: [CaptionSpan], chunk: CleanupChunk) -> [CaptionSpan] {
        let flagged = flags(chunk)
        return spans.map { span in
            guard span.text.contains(TranscriptRedactor.placeholder) else { return span }
            let lo = span.firstWord - chunk.firstWord
            let hi = span.lastWord - chunk.firstWord
            guard lo >= 0, hi < chunk.words.count, lo <= hi else { return span }
            var runs: [String] = []
            var run: [String] = []
            for index in lo...hi {
                if flagged.contains(index) {
                    run.append(chunk.words[index])
                } else if !run.isEmpty {
                    runs.append(run.joined(separator: " "))
                    run = []
                }
            }
            if !run.isEmpty { runs.append(run.joined(separator: " ")) }
            let pieces = span.text.components(separatedBy: TranscriptRedactor.placeholder)
            let text: String
            if pieces.count - 1 == runs.count {
                text = zip(pieces, runs + [""]).map { $0 + $1 }.joined()
            } else {
                text = chunk.words[lo...hi].joined(separator: " ")
            }
            return CaptionSpan(firstWord: span.firstWord, lastWord: span.lastWord, text: text)
        }
    }
}
