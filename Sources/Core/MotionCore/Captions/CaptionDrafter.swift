import BugeyeCore

/// The raw split of a transcript into captions (spec §5.5 draftSpans).
public enum CaptionDrafter {
    public static func spans(_ transcript: SpeechTranscript) -> [CaptionSpan] {
        let words = transcript.words
        var spans: [CaptionSpan] = []
        var first = 0
        var text = ""
        var parts = 0
        for i in words.indices {
            let piece = CaptionText.normalised(words[i].text)
            if parts > 0 || i > first {
                let previous = words[i - 1]
                let lasted = previous.range.end - words[first].range.start
                let previousText = previous.text.trimmingCharacters(in: .whitespacesAndNewlines)
                let joined = piece.isEmpty ? text : (text.isEmpty ? piece : text + " " + piece)
                let split =
                    words[i].range.start - previous.range.end >= CaptionRules.pauseSplit
                    || joined.count > CaptionRules.maxDraftCharacters
                    || words[i].range.end - words[first].range.start > CaptionRules.maxDraftSpeech
                    || (previousText.last.map { ".?!".contains($0) } == true && lasted >= CaptionRules.sentenceMinimum)
                    || (text.count >= CaptionRules.softBreakLength && previousText.hasSuffix(","))
                if split {
                    spans.append(CaptionSpan(firstWord: first, lastWord: i - 1, text: text))
                    first = i
                    text = ""
                    parts = 0
                }
            }
            if !piece.isEmpty { text = text.isEmpty ? piece : text + " " + piece }
            parts += 1
        }
        if !words.isEmpty { spans.append(CaptionSpan(firstWord: first, lastWord: words.count - 1, text: text)) }
        return spans
    }
}

/// Whitespace handling shared by the caption code.
enum CaptionText {
    /// Trimmed; runs of whitespace (newlines included) become one space. Per Unicode scalar, so a combining mark
    /// after a space (one `Character` that `isWhitespace` accepts) is kept, as `RecordingEdit.captionText` does
    /// (final review M1).
    static func normalised(_ text: String) -> String {
        var out = String.UnicodeScalarView()
        var pendingSpace = false
        for scalar in text.unicodeScalars {
            if scalar.properties.isWhitespace {
                pendingSpace = !out.isEmpty
            } else {
                if pendingSpace { out.append(" ") }
                pendingSpace = false
                out.append(scalar)
            }
        }
        return String(out)
    }
}
