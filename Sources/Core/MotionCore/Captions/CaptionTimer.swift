import BugeyeCore

/// Cues timed from their words (spec §5.5 timedCues, Z10, Z20).
public enum CaptionTimer {
    public static func cues(_ spans: [CaptionSpan], transcript: SpeechTranscript, duration: Double) -> [CaptionCue] {
        let words = transcript.words
        // Valid spans only: in range, first ≤ last, after the previous kept one (plan P10).
        var valid: [CaptionSpan] = []
        for span in spans {
            guard span.firstWord >= 0, span.firstWord <= span.lastWord, span.lastWord < words.count else { continue }
            if let previous = valid.last, span.firstWord <= previous.lastWord { continue }
            valid.append(span)
        }
        let duration = duration.isFinite ? max(0, duration) : 0
        var cues: [CaptionCue] = []
        var pushedStart: Double?
        for (i, span) in valid.enumerated() {
            let text = CaptionText.normalised(span.text)
            let lastEnd = words[span.lastWord].range.end
            let wordStart = words[span.firstWord].range.start
            var start = wordStart
            if let pushed = pushedStart { start = max(start, pushed) }
            if let previous = cues.last { start = max(start, previous.range.end) }
            // Pushes don't chain (final review I1): a start pushed past this span's speech + linger, or leaving no
            // room before the end, joins the previous cue when the text fits.
            if var previous = cues.last, start > wordStart,
                start > lastEnd + CaptionRules.linger || start + CaptionCue.minimumDuration > duration
            {
                let joined = previous.text.isEmpty ? text : (text.isEmpty ? previous.text : previous.text + " " + text)
                if joined.count <= CaptionCue.maxCharacters {
                    previous.text = joined
                    previous.range.end = min(max(previous.range.end, lastEnd + CaptionRules.linger), duration)
                    cues[cues.count - 1] = previous
                    pushedStart = nil
                    continue
                }
            }
            var end = lastEnd + CaptionRules.linger
            end = max(end, start + max(CaptionRules.minimumShow, Double(text.count) / CaptionRules.readingRate))
            if lastEnd - start > CaptionRules.maxBeyondSpeech {
                end = lastEnd + CaptionRules.linger
            } else {
                end = min(end, start + CaptionRules.maxBeyondSpeech)
            }
            pushedStart = nil
            if i + 1 < valid.count {
                let nextStart = words[valid[i + 1].firstWord].range.start
                end = max(min(end, nextStart - CaptionRules.gap), lastEnd)
            }
            if end - start < CaptionCue.minimumDuration - 1e-9 {
                end = start + CaptionCue.minimumDuration
                pushedStart = end + CaptionRules.gap
            }
            // Into [0, duration]; a cue the clamp leaves short starts earlier, never before the previous end + gap.
            var range = MediaRange(start: start, end: end).clamped(to: MediaRange(start: 0, end: duration))
            // Only ever earlier (a float-short 0.3 s cue must not be pushed later by the floor, final review I1).
            if range.duration < CaptionCue.minimumDuration - 1e-9 {
                let floor = cues.last.map { $0.range.end + CaptionRules.gap } ?? 0
                range.start = min(range.start, max(range.end - CaptionCue.minimumDuration, floor, 0))
            }
            cues.append(CaptionCue(range: range, text: text, kind: .speech))
        }
        return cues
    }
}
