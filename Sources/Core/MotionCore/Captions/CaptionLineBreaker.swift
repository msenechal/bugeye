import BugeyeCore

/// A cue's text in at most two lines of at most 42 characters (spec §5.5 captionLines, Z11). Characters are
/// `Character`s (graphemes).
public enum CaptionLineBreaker {
    /// Words line 1 must not end on (lowercased, punctuation stripped).
    public static let weakEndings: Set<String> = [
        "a", "an", "the", "to", "of", "and", "or", "but", "in", "on", "at", "for", "with", "from", "by", "as", "is",
        "my", "your", "this", "that",
    ]

    public static func lines(_ text: String) -> [String] {
        let text = Array(CaptionText.normalised(text))
        let limit = CaptionCue.maxLineCharacters
        guard !text.isEmpty else { return [] }
        guard text.count > limit else { return [String(text)] }
        var best: (score: Int, split: Int)?
        for (i, character) in text.enumerated() where character == " " {
            let len1 = i
            let len2 = text.count - i - 1
            guard len1 <= limit, len2 <= limit else { continue }
            var score = abs(len1 - len2)
            if len1 > len2 { score += 2 }
            if let last = text[i - 1].unicodeScalars.first, ",.;:?!".unicodeScalars.contains(last),
                text[i - 1].unicodeScalars.count == 1
            {
                score -= 6
            }
            if weakEndings.contains(lastWord(text[..<i])) { score += 8 }
            if best == nil || score < best!.score { best = (score, i) }
        }
        if let best {
            return [String(text[..<best.split]), String(text[(best.split + 1)...])]
        }
        // No split fits: the longest prefix ending at a space within 42, else the first 42.
        let line1: [Character]
        var rest: [Character]
        if let space = text[...limit].lastIndex(of: " "), space > 0 {
            line1 = Array(text[..<space])
            rest = Array(text[(space + 1)...])
        } else {
            line1 = Array(text[..<limit])
            rest = Array(text[limit...])
            while rest.first == " " { rest.removeFirst() }
        }
        if rest.count > limit { rest = Array(rest[..<(limit - 1)]) + ["…"] }
        return rest.isEmpty ? [String(line1)] : [String(line1), String(rest)]
    }

    private static func lastWord(_ line: ArraySlice<Character>) -> String {
        let word = line.split(separator: " ").last.map { String($0) } ?? ""
        return word.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.symbols))
    }
}
