import BugeyeCore
import Foundation

/// Accepts a cleaner's answer only if it keeps to the chunk's words (captions §5.6, S3).
public enum CleanupValidator {
    public static let maxLeftOutRun = 3
    public static let maxLeftOutShare = 0.15
    public static let minSimilarity = 0.6
    public static let maxWordsPerSpan = 40

    public static func isValid(_ spans: [CaptionSpan], for chunk: CleanupChunk) -> Bool {
        let a = chunk.firstWord
        let b = chunk.lastWord
        guard !spans.isEmpty, b >= a else { return false }
        // 1. Inside the chunk, in order, no overlap.
        var next = a
        var leftOut: [Int] = []
        for span in spans {
            guard span.firstWord >= next, span.firstWord <= span.lastWord, span.lastWord <= b else { return false }
            if span.firstWord > next { leftOut.append(span.firstWord - next) }
            next = span.lastWord + 1
        }
        if next <= b { leftOut.append(b - next + 1) }
        // 2. Left-out runs of at most 3 words, at most 15 % in all.
        guard leftOut.allSatisfy({ $0 <= maxLeftOutRun }) else { return false }
        guard Double(leftOut.reduce(0, +)) <= maxLeftOutShare * Double(chunk.words.count) else { return false }
        for span in spans {
            // 3. Text.
            let trimmed = span.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !span.text.contains(where: \.isNewline),
                span.text.count <= CaptionCue.maxCharacters
            else { return false }
            // 5. At most 40 words.
            guard span.lastWord - span.firstWord + 1 <= maxWordsPerSpan else { return false }
            // 4. Faithful.
            let words = chunk.words[(span.firstWord - a)...(span.lastWord - a)].joined()
            guard similarity(EditDistance.normalized(span.text), EditDistance.normalized(words)) >= minSimilarity
            else { return false }
        }
        return true
    }

    /// 1 − distance ÷ max(length); 1 when both are empty.
    static func similarity(_ x: String, _ y: String) -> Double {
        let longest = max(x.count, y.count)
        guard longest > 0 else { return 1 }
        return 1 - Double(EditDistance.levenshtein(x, y)) / Double(longest)
    }
}
