import Foundation

/// One attributed run of a final speech result (captions §5.4): its text, its audio time range when the recogniser
/// gave one, and its confidence. The speech adapter builds these from `SpeechTranscriber`'s `AttributedString`.
public struct SpeechRun: Hashable, Sendable {
    public var text: String
    public var range: MediaRange?
    public var confidence: Double?

    public init(text: String, range: MediaRange?, confidence: Double? = nil) {
        self.text = text
        self.range = range
        self.confidence = confidence
    }
}

/// Turns speech runs into words (captions §5.4). Pure, so it is tested on Linux.
public enum SpeechWords {
    /// Each run with a time range gives words: its text split on whitespace; one token takes the run's range, several
    /// share it in proportion to their character counts. A run without a range, or of punctuation only, is appended to
    /// the previous word's text (before any word, it is put in
    /// front of the next one; if no word follows, it is dropped). Words are sorted by start and
    /// made non-overlapping: a word starting before the previous one ends starts at that end.
    public static func words(from runs: [SpeechRun]) -> [SpokenWord] {
        var words: [SpokenWord] = []
        var pending = ""
        for run in runs {
            let tokens = run.text.split(whereSeparator: \.isWhitespace).map(String.init)
            guard !tokens.isEmpty else { continue }
            let hasLetters = run.text.contains { $0.isLetter || $0.isNumber }
            guard let range = run.range, hasLetters, range.start.isFinite, range.end.isFinite else {
                let piece = tokens.joined(separator: " ")
                if words.isEmpty {
                    pending += piece
                } else {
                    let separator = run.text.first?.isWhitespace == true ? " " : ""
                    words[words.count - 1].text += separator + piece
                }
                continue
            }
            let total = Double(tokens.reduce(0) { $0 + $1.count })
            var start = range.start
            for (index, token) in tokens.enumerated() {
                let share = range.duration * Double(token.count) / max(total, 1)
                let end = index == tokens.count - 1 ? max(range.end, start) : start + share
                var text = token
                if !pending.isEmpty {
                    text = pending + text
                    pending = ""
                }
                words.append(
                    SpokenWord(text: text, range: MediaRange(start: start, end: end), confidence: run.confidence))
                start = end
            }
        }
        words.sort { $0.range.start < $1.range.start }
        for index in words.indices.dropFirst() where words[index].range.start < words[index - 1].range.end {
            words[index].range.start = words[index - 1].range.end
            words[index].range.end = max(words[index].range.end, words[index].range.start)
        }
        return words
    }
}
