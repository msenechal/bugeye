import Foundation

/// The text rules of `design/07` §2.5, all on (captions S7), run over text before anything reaches Claude (S16).
/// Every rule is an `NSRegularExpression` or plain code, so it behaves the same on Linux and macOS: `email` and
/// `phoneOrIP` use portable regexes instead of `NSDataDetector` (plan ruling P4).
public enum TranscriptRedactor {
    /// What a flagged word is sent as.
    public static let placeholder = "[redacted]"

    /// The indices of the words that overlap a match when the words are joined by single spaces (S16).
    public static func flaggedWords(_ words: [String]) -> Set<Int> {
        let text = words.joined(separator: " ")
        let matches = ranges(in: text)
        guard !matches.isEmpty else { return [] }
        var flagged = Set<Int>()
        var offset = 0
        for (index, word) in words.enumerated() {
            let length = (word as NSString).length
            let wordRange = NSRange(location: offset, length: length)
            if matches.contains(where: { overlaps($0, wordRange) }) { flagged.insert(index) }
            offset += length + 1
        }
        return flagged
    }

    /// The words, each flagged one replaced by `placeholder`.
    public static func redactWords(_ words: [String]) -> [String] {
        let flagged = flaggedWords(words)
        return words.enumerated().map { flagged.contains($0.offset) ? placeholder : $0.element }
    }

    /// `text` split on single spaces, redacted word by word, joined again.
    public static func redact(_ text: String) -> String {
        redactWords(text.components(separatedBy: " ")).joined(separator: " ")
    }

    /// Whether any rule matches in `text`.
    public static func flags(_ text: String) -> Bool { !ranges(in: text).isEmpty }

    /// Every rule's ranges in `text` (UTF-16).
    public static func ranges(in text: String) -> [NSRange] {
        var taken: [NSRange] = []
        taken += privateKeyBlocks(text)
        taken += prefixSecrets(text) + awsKeys(text) + jwts(text) + keyValueSecrets(text)
        taken += urlCredentials(text) + authorizationTokens(text)
        taken += cards(text) + emails(text) + phones(text) + ipv4(text)
        return taken + highEntropy(text, excluding: taken)
    }

    // MARK: secret

    static func prefixSecrets(_ text: String) -> [NSRange] {
        matches(
            #"(?<![A-Za-z0-9])(?:(?:sk-ant-|sk-proj-|sk-|ghp_|gho_|ghs_|github_pat_|xoxb-|xoxp-|glpat-|AIza)[A-Za-z0-9_\-]{16,}|SG\.[A-Za-z0-9_\-]{16,}(?:\.[A-Za-z0-9_\-]+)?)"#,
            in: text)
    }

    static func awsKeys(_ text: String) -> [NSRange] {
        matches(#"(?<![A-Za-z0-9])(?:AKIA|ASIA)[A-Z0-9]{16}(?![A-Za-z0-9])"#, in: text)
    }

    static func jwts(_ text: String) -> [NSRange] {
        matches(#"(?<![A-Za-z0-9_\-])eyJ[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+"#, in: text)
    }

    static let keyWords = #"(?:password|passwd|pwd|secret|token|api_key|apikey|access_key)(?![A-Za-z0-9_])"#

    /// Only the value (group 1) is flagged.
    static func keyValueSecrets(_ text: String) -> [NSRange] {
        matches(#"(?i)"# + keyWords + #"["']?\s?[=:]\s?["']?([^\s"']{6,})"#, in: text, group: 1)
    }

    /// From a `-----BEGIN … PRIVATE KEY-----` to the next `-----END…` (or the end of the text).
    static func privateKeyBlocks(_ text: String) -> [NSRange] {
        matches(#"-----BEGIN[^-]*PRIVATE KEY-----.*?(?:-----END[^-]*-----|$)"#, in: text, dotAll: true)
    }

    // MARK: connectionString

    static func urlCredentials(_ text: String) -> [NSRange] {
        matches(#"(?i)(?<![A-Za-z0-9+.\-])[a-z][a-z0-9+.\-]*://([^\s:/@]*:[^\s/@]+)@"#, in: text, group: 1)
    }

    static func authorizationTokens(_ text: String) -> [NSRange] {
        matches(#"(?i)authorization:\s*(?:bearer|basic)\s+([A-Za-z0-9\-._~+/]+=*)"#, in: text, group: 1)
    }

    // MARK: card

    /// 13–19 digits grouped by single spaces or dashes, first digit 2–6, Luhn-valid.
    static func cards(_ text: String) -> [NSRange] {
        let ns = text as NSString
        return matches(#"(?<![0-9A-Za-z]|\d[ \-])\d(?:[ \-]?\d){12,18}(?![0-9A-Za-z]|[ \-]\d)"#, in: text).filter {
            let digits = ns.substring(with: $0).filter(\.isASCII).compactMap(\.wholeNumberValue)
            guard let first = digits.first, (2...6).contains(first) else { return false }
            return luhn(digits)
        }
    }

    static func luhn(_ digits: [Int]) -> Bool {
        var sum = 0
        for (index, digit) in digits.reversed().enumerated() {
            if index % 2 == 1 {
                let doubled = digit * 2
                sum += doubled > 9 ? doubled - 9 : doubled
            } else {
                sum += digit
            }
        }
        return sum % 10 == 0
    }

    // MARK: email, phoneOrIP (portable regexes, R4)

    static func emails(_ text: String) -> [NSRange] {
        matches(
            #"(?<![A-Za-z0-9._%+\-])[A-Za-z0-9._%+\-]+@[A-Za-z0-9](?:[A-Za-z0-9\-]*[A-Za-z0-9])?(?:\.[A-Za-z0-9](?:[A-Za-z0-9\-]*[A-Za-z0-9])?)*\.[A-Za-z]{2,}(?![A-Za-z0-9\-])"#,
            in: text)
    }

    /// North American numbers (`(415) 555-0132`, `415-555-0132`, `+1 415 555 0132`) and international numbers that
    /// start with `+` (`+44 20 7946 0958`, `+33 6 12 34 56 78`).
    static func phones(_ text: String) -> [NSRange] {
        let northAmerican =
            #"(?<![0-9A-Za-z+.\-])(?:\+?1[ .\-]?)?(?:\(\d{3}\)\s?|\d{3}[ .\-]?)\d{3}[ .\-]?\d{4}(?![0-9A-Za-z]|[.\-]\d)"#
        let international = #"(?<![0-9A-Za-z+])\+\d{1,3}(?:[ .\-]?\(?\d{1,4}\)?){2,5}(?![0-9A-Za-z])"#
        return matches(northAmerican, in: text)
            + matches(international, in: text).filter { range in
                (text as NSString).substring(with: range).filter(\.isNumber).count >= 8
            }
    }

    /// Each octet ≤ 255; `127.0.0.1` and `0.0.0.0` are left alone.
    static func ipv4(_ text: String) -> [NSRange] {
        let ns = text as NSString
        return matches(#"(?<![0-9.])(?:\d{1,3}\.){3}\d{1,3}(?![0-9]|\.\d)"#, in: text).filter {
            let address = ns.substring(with: $0)
            guard address != "127.0.0.1", address != "0.0.0.0" else { return false }
            return address.split(separator: ".").allSatisfy { (Int($0) ?? 256) <= 255 }
        }
    }

    // MARK: highEntropy

    static func highEntropy(_ text: String, excluding taken: [NSRange]) -> [NSRange] {
        let ns = text as NSString
        let hasKeyWord = !matches("(?i)" + keyWords, in: text).isEmpty
        return matches(#"[A-Za-z0-9+/_\-]{24,}=*"#, in: text).filter { range in
            guard !taken.contains(where: { overlaps($0, range) }) else { return false }
            let run = ns.substring(with: range)
            guard entropy(run) >= 3.5 else { return false }
            let before = ns.substring(to: range.location)
            if isHex(run) || isUUID(run) || isPath(run, before: before) { return hasKeyWord }
            return characterClasses(run) >= 3 && !isPublicShape(run, before: before)
        }
    }

    static func entropy(_ run: String) -> Double {
        var counts: [Character: Int] = [:]
        for character in run { counts[character, default: 0] += 1 }
        let total = Double(run.count)
        return counts.values.reduce(0) { sum, count in
            let p = Double(count) / total
            return sum - p * log2(p)
        }
    }

    static func isHex(_ run: String) -> Bool { run.allSatisfy(\.isHexDigit) }

    static func isUUID(_ run: String) -> Bool {
        let parts = run.split(separator: "-", omittingEmptySubsequences: false)
        return parts.map(\.count) == [8, 4, 4, 4, 12] && parts.allSatisfy { $0.allSatisfy(\.isHexDigit) }
    }

    static func isPath(_ run: String, before: String) -> Bool {
        if run.hasPrefix("/") || before.hasSuffix("~") || before.hasSuffix(".") { return true }
        return run.filter { $0 == "/" }.count >= 2 && !run.contains("+") && !run.contains("=")
    }

    /// Lowercase, uppercase, digit, and a symbol in `+/=` (`-` and `_` join words).
    static func characterClasses(_ run: String) -> Int {
        [
            run.contains(where: { $0.isASCII && $0.isLowercase }),
            run.contains(where: { $0.isASCII && $0.isUppercase }),
            run.contains(where: { $0.isASCII && $0.isNumber }),
            run.contains(where: { "+/=".contains($0) }),
        ].filter { $0 }.count
    }

    /// `design/07` §2.5's public random-looking shapes (`isNotASecret`).
    static func isPublicShape(_ run: String, before: String) -> Bool {
        let parts = run.split(whereSeparator: { $0 == "-" || $0 == "_" })
        if parts.count >= 4, parts.allSatisfy({ $0.count <= 12 }) { return true }
        if ["sha256-", "sha384-", "sha512-"].contains(where: run.hasPrefix) { return true }
        if before.hasSuffix(";base64,") { return true }
        if let first = run.first, first.isLetter, run.count >= 33, run.dropFirst().allSatisfy(\.isHexDigit) {
            return true
        }
        return !matches(#"(?:ssh-[a-z0-9]+|ecdsa-sha2-[a-z0-9]+) $"#, in: before).isEmpty
    }

    // MARK: helpers

    static func overlaps(_ a: NSRange, _ b: NSRange) -> Bool {
        a.location < b.location + b.length && b.location < a.location + a.length
    }

    static func matches(_ pattern: String, in text: String, group: Int = 0, dotAll: Bool = false) -> [NSRange] {
        let length = (text as NSString).length
        guard let regex = try? NSRegularExpression(pattern: pattern, options: dotAll ? [.dotMatchesLineSeparators] : [])
        else {
            // Fail closed (claude-review of #38): a rule that can't run flags everything, so nothing slips through.
            return length > 0 ? [NSRange(location: 0, length: length)] : []
        }
        return regex.matches(in: text, range: NSRange(location: 0, length: length)).compactMap {
            let range = $0.range(at: group)
            return range.location == NSNotFound || range.length == 0 ? nil : range
        }
    }
}
