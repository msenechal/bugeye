import BugeyeCore
import Foundation

/// The on-screen vocabulary of one recording, ranked (captions §5.3, S8, S15).
public struct ScreenVocabulary: Hashable, Sendable {
    /// Best first: weight descending (element titles and app names 3 per occurrence, OCR terms 1), then alphabetical.
    public var terms: [String]

    public init(terms: [String]) { self.terms = terms }

    public static let recogniserLimit = 100
    public static let chunkLimit = 30
    public static let claudeLimit = 150

    /// For the speech recogniser: the top 100.
    public var local: [String] { Array(terms.prefix(Self.recogniserLimit)) }

    /// For one on-device chunk: the top 30, those that resemble a word of the chunk first (each group in rank order).
    public func local(forChunk words: [String]) -> [String] {
        let spoken = VocabularyBuilder.spokenForms(words)
        let (matching, rest) = terms.reduce(into: ([String](), [String]())) { groups, term in
            if VocabularyBuilder.resembles(term, spoken: spoken) {
                groups.0.append(term)
            } else {
                groups.1.append(term)
            }
        }
        return Array((matching + rest).prefix(Self.chunkLimit))
    }

    /// For Claude (S8, S15): only the terms that resemble a spoken word, the top 150, minus anything the redactor
    /// flags.
    public func forClaude(transcript words: [String]) -> [String] {
        let spoken = VocabularyBuilder.spokenForms(words)
        return Array(terms.filter { VocabularyBuilder.resembles($0, spoken: spoken) }.prefix(Self.claudeLimit))
            .filter { !TranscriptRedactor.flags($0) }
    }
}

/// Builds the on-screen vocabulary and picks the keyframes OCR reads (captions §5.3). Pure.
public enum VocabularyBuilder {
    public static let keyframeCount = 12

    /// 0.5 s, 0.5 s after each focus line, then evenly spaced through the source until there are 12; with no
    /// timeline, 12 evenly spaced. Sorted, inside the source, at most 12 (ledger ruling R6).
    public static func keyframeTimes(timeline: TimelineFile?, duration: Double) -> [Double] {
        guard duration.isFinite, duration > 0 else { return [] }
        guard let timeline else {
            return (0..<keyframeCount).map { duration * (Double($0) + 0.5) / Double(keyframeCount) }
        }
        var times: [Double] = [min(0.5, duration / 2)]
        for line in timeline.lines {
            guard case .focus = line.event else { continue }
            let t = Double(line.t) / 1000 + 0.5
            if t < duration, !times.contains(t) { times.append(t) }
        }
        times = Array(times.prefix(keyframeCount))
        let fill = keyframeCount - times.count
        times += (0..<fill).map { duration * Double($0 + 1) / Double(fill + 1) }
        return times.sorted()
    }

    /// The ranked vocabulary from the timeline's element titles and app names (3 per occurrence) and OCR lines (1).
    public static func build(timeline: TimelineFile?, ocrLines: [String]) -> ScreenVocabulary {
        var weights: [String: Int] = [:]
        var spellings: [String: [String: Int]] = [:]
        func add(_ term: String, _ weight: Int) {
            let key = term.lowercased()
            weights[key, default: 0] += weight
            spellings[key, default: [:]][term, default: 0] += weight
        }
        for title in timelineTitles(timeline) {
            for term in terms(in: title, asTitle: true) { add(term, 3) }
        }
        for line in ocrLines {
            for term in terms(in: line, asTitle: false) { add(term, 1) }
        }
        let ranked = weights.map { key, weight -> (String, Int) in
            let spelling = spellings[key, default: [:]].max { a, b in
                a.value != b.value ? a.value < b.value : a.key > b.key
            }
            return (spelling?.key ?? key, weight)
        }
        .sorted { a, b in a.1 != b.1 ? a.1 > b.1 : a.0 < b.0 }
        return ScreenVocabulary(terms: ranked.map(\.0))
    }

    /// Element titles and app names, one per occurrence.
    static func timelineTitles(_ timeline: TimelineFile?) -> [String] {
        (timeline?.lines ?? []).compactMap { line in
            switch line.event {
            case .element(_, let element): element.title
            case .focus(let app, _, _, _): app
            default: nil
            }
        }
    }

    static let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",;:()[]{}\"'/\\|<>"))

    /// Name-like tokens of `string` (§5.3); with `asTitle`, the whole string too when it has 2–4 words.
    public static func terms(in string: String, asTitle: Bool) -> [String] {
        var found = string.components(separatedBy: separators).compactMap { token -> String? in
            var token = token
            while token.hasSuffix(".") { token.removeLast() }
            return isNameLike(token) ? token : nil
        }
        if asTitle {
            let phrase = string.split(whereSeparator: \.isWhitespace).joined(separator: " ")
            let count = phrase.split(separator: " ").count
            if (2...4).contains(count), (2...40).contains(phrase.count) { found.append(phrase) }
        }
        return found
    }

    static func isNameLike(_ token: String) -> Bool {
        guard (2...40).contains(token.count), token.contains(where: \.isLetter) else { return false }
        if token.dropFirst().contains(where: \.isUppercase) { return true }
        if token.contains(where: \.isNumber) { return true }
        guard let first = token.first, first.isUppercase, token.count >= 3, token.allSatisfy(\.isLetter) else {
            return false
        }
        return !VocabularyStopWords.words.contains(token.lowercased())
    }

    /// The normalised spoken words and the joined windows a term is compared with.
    struct SpokenForms {
        var words: [String]
        func windows(_ size: Int) -> Set<String> {
            guard size >= 2, words.count >= size else { return [] }
            return Set((0...(words.count - size)).map { words[$0..<($0 + size)].joined() })
        }
    }

    static func spokenForms(_ words: [String]) -> SpokenForms {
        SpokenForms(words: words.map(EditDistance.normalized).filter { !$0.isEmpty })
    }

    /// §5.3: normalised length ≥ 4, and Damerau–Levenshtein distance ≤ max(1, length ÷ 4) to one spoken word, or to
    /// as many adjacent spoken words joined as the term has words (at least two).
    static func resembles(_ term: String, spoken: SpokenForms) -> Bool {
        let normal = EditDistance.normalized(term)
        guard normal.count >= 4 else { return false }
        let limit = max(1, normal.count / 4)
        let size = max(2, term.split(whereSeparator: \.isWhitespace).count)
        let candidates = Set(spoken.words).union(spoken.windows(size))
        return candidates.contains { candidate in
            abs(candidate.count - normal.count) <= limit && EditDistance.damerauLevenshtein(normal, candidate) <= limit
        }
    }
}
