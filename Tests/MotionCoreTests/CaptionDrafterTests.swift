import BugeyeCore
import Foundation
import MotionCore
import Testing

func word(_ text: String, _ start: Double, _ end: Double) -> SpokenWord {
    SpokenWord(text: text, range: MediaRange(start: start, end: end))
}

@Suite struct CaptionRulesTests {
    @Test func everyConstantHasTheSpecsValue() {
        #expect(CaptionRules.pauseSplit == 0.7)
        #expect(CaptionRules.maxDraftSpeech == 6.0)
        #expect(CaptionRules.sentenceMinimum == 1.0)
        #expect(CaptionRules.softBreakLength == 60)
        #expect(CaptionRules.maxDraftCharacters == 84)
        #expect(CaptionRules.linger == 0.3)
        #expect(CaptionRules.minimumShow == 1.0)
        #expect(CaptionRules.readingRate == 17)
        #expect(CaptionRules.maxBeyondSpeech == 7.0)
        #expect(CaptionRules.gap == 0.083)
        #expect(CaptionRules.actionLead == 0.2)
        #expect(CaptionRules.actionShow == 2.0)
        #expect(CaptionRules.actionRepeat == 2.0)
        #expect(CaptionRules.actionExtend == 1.8)
        #expect(CaptionRules.actionMinimum == 0.6)
        #expect(CaptionRules.maxNameLength == 40)
        #expect(CaptionRules.subtitleMinimum == 0.2)
    }
}

/// Spec §5.5 draftSpans: one test per rule.
@Suite struct CaptionDrafterTests {
    static func spans(_ words: [SpokenWord]) -> [CaptionSpan] { CaptionDrafter.spans(SpeechTranscript(words: words)) }

    @Test func noWordsNoSpans() {
        #expect(Self.spans([]).isEmpty)
    }

    @Test func wordsJoinWithOneSpace() {
        #expect(
            Self.spans([word(" Click ", 0, 0.3), word("Save,", 0.35, 0.6)]) == [
                CaptionSpan(firstWord: 0, lastWord: 1, text: "Click Save,")
            ])
    }

    @Test func aPauseOfSevenTenthsSplits() {
        let split = Self.spans([word("Hello", 0, 0.4), word("world", 1.1, 1.5)])
        #expect(split.map(\.firstWord) == [0, 1])
        let kept = Self.spans([word("Hello", 0, 0.4), word("world", 1.09, 1.5)])
        #expect(kept.map(\.firstWord) == [0])
    }

    @Test func moreThan84CharactersSplits() {
        // Eight 9-letter words are 79 characters; a ninth would make 89.
        let words = (0..<9).map { word("abcdefghi", Double($0) * 0.1, Double($0) * 0.1 + 0.08) }
        let spans = Self.spans(words)
        #expect(spans.map(\.firstWord) == [0, 8])
        #expect(spans[0].text.count == 79)
    }

    @Test func moreThanSixSecondsOfSpeechSplits() {
        let words = (0..<8).map { word("w\($0)", Double($0), Double($0) + 0.5) }
        // word 5 ends at 5.5 (≤ 6), word 6 at 6.5 (> 6)
        #expect(Self.spans(words).map(\.firstWord) == [0, 6])
    }

    @Test func aSentenceEndSplitsOnceTheSpanHasLastedASecond() {
        let long = Self.spans([word("We", 0, 0.4), word("start.", 0.5, 1.0), word("Then", 1.1, 1.3)])
        #expect(long.map(\.firstWord) == [0, 2])
        let short = Self.spans([word("Okay.", 0, 0.5), word("Then", 0.6, 0.8)])
        #expect(short.map(\.firstWord) == [0])
        let question = Self.spans([word("Ready?", 0, 1.2), word("Yes!", 1.3, 1.6), word("Go", 1.7, 1.8)])
        #expect(question.map(\.firstWord) == [0, 1])
    }

    @Test func aCommaSplitsOnceTheSpanHas60Characters() {
        // 59 characters then "end," — at 64 characters, a comma before the next word splits.
        let base = (0..<6).map { word("abcdefghi", Double($0) * 0.1, Double($0) * 0.1 + 0.08) }
        let long = base + [word("end,", 0.6, 0.65), word("next", 0.7, 0.75)]
        #expect(Self.spans(long).map(\.firstWord) == [0, 7])
        let short = [word("Yes,", 0, 0.1), word("next", 0.2, 0.3)]
        #expect(Self.spans(short).map(\.firstWord) == [0])
    }
}

/// Spec §5.5 timedCues: one test per rule.
@Suite struct CaptionTimerTests {
    static func cues(_ words: [SpokenWord], _ spans: [(Int, Int)], duration: Double = 100) -> [CaptionCue] {
        let transcript = SpeechTranscript(words: words)
        let spans = spans.map { first, last in
            let valid = first >= 0 && first <= last && last < words.count
            return CaptionSpan(
                firstWord: first, lastWord: last,
                text: valid ? words[first...last].map(\.text).joined(separator: " ") : "invalid")
        }
        return CaptionTimer.cues(spans, transcript: transcript, duration: duration)
    }

    static func close(_ cue: CaptionCue?, _ start: Double, _ end: Double) -> Bool {
        guard let cue else { return false }
        return abs(cue.range.start - start) < 1e-9 && abs(cue.range.end - end) < 1e-9
    }

    @Test func aCueLingersAfterItsLastWord() {
        let words = [word("Hello", 0, 1), word("there", 1.1, 2.5)]
        #expect(Self.close(Self.cues(words, [(0, 1)]).first, 0, 2.8))
    }

    @Test func aCueShowsAtLeastASecond() {
        #expect(Self.close(Self.cues([word("Hi", 1, 1.2)], [(0, 0)]).first, 1, 2))
    }

    @Test func aCueShowsLongEnoughToReadAt17CharactersASecond() {
        let text = String(repeating: "abcd ", count: 13) + "abc"  // 68 characters: 4 s
        let cues = CaptionTimer.cues(
            [CaptionSpan(firstWord: 0, lastWord: 0, text: text)],
            transcript: SpeechTranscript(words: [word(text, 0, 1)]),
            duration: 100)
        #expect(Self.close(cues.first, 0, 4))
    }

    @Test func aCueEndsAtMostSevenSecondsAfterItsStart() {
        let text = String(repeating: "x", count: 150)  // 8.8 s to read
        let short = CaptionTimer.cues(
            [CaptionSpan(firstWord: 0, lastWord: 0, text: text)],
            transcript: SpeechTranscript(words: [word(text, 0, 1)]),
            duration: 100)
        #expect(Self.close(short.first, 0, 7))
        // Unless the speech itself is longer.
        let long = CaptionTimer.cues(
            [CaptionSpan(firstWord: 0, lastWord: 0, text: text)],
            transcript: SpeechTranscript(words: [word(text, 0, 8)]),
            duration: 100)
        #expect(Self.close(long.first, 0, 8.3))
    }

    @Test func aCueEndsTwoFramesBeforeTheNext() {
        let words = [word("Hello", 0, 0.2), word("there", 0.3, 0.5), word("Next", 0.9, 1.2)]
        let cues = Self.cues(words, [(0, 1), (2, 2)])
        #expect(Self.close(cues.first, 0, 0.9 - 0.083))
    }

    @Test func butNeverBeforeItsLastWordEnds() {
        let words = [word("Hello", 0, 0.4), word("there", 0.5, 0.85), word("Next", 0.9, 1.2)]
        #expect(Self.close(Self.cues(words, [(0, 1), (2, 2)]).first, 0, 0.85))
    }

    @Test func aOneWordOkayKeepsItsCueAndPushesTheNext() {
        // Z20: "Okay." then the next span 0.1 s later.
        let words = [word("Okay.", 0, 0.15), word("Now", 0.25, 0.5), word("we", 0.55, 0.7)]
        let cues = Self.cues(words, [(0, 0), (1, 2)])
        #expect(cues.count == 2)
        #expect(Self.close(cues.first, 0, 0.3))
        #expect(abs(cues[1].range.start - 0.383) < 1e-9)
        var edit = RecordingEdit(
            capture: CaptureID(), duration: 10,
            geometry: VideoGeometry(
                pixelSize: Size2D(width: 2, height: 2), pointSize: Size2D(width: 1, height: 1), frameRate: 60))
        edit.captions = cues
        #expect(edit.normalized().captions.count == 2)
    }

    @Test func theLastCueStartsEarlierRatherThanBeClampedShort() {
        let words = [word("Hello", 1, 2), word("End", 9.9, 9.95)]
        let cues = Self.cues(words, [(0, 0), (1, 1)], duration: 10)
        #expect(Self.close(cues.last, 9.7, 10))
    }

    @Test func invalidSpansAreSkippedAndTheRestKept() {
        let words = [word("a", 0, 0.5), word("b", 1, 1.5), word("c", 2, 2.5), word("d", 3, 3.5)]
        let cues = Self.cues(words, [(0, 1), (1, 1), (3, 2), (5, 6), (-1, 0), (2, 3)])
        #expect(cues.map(\.text) == ["a b", "c d"])
    }

    @Test func textIsNormalisedAndTheKindIsSpeech() {
        let cues = CaptionTimer.cues(
            [CaptionSpan(firstWord: 0, lastWord: 0, text: "  Hello \n world ")],
            transcript: SpeechTranscript(words: [word("Hello", 0, 1)]), duration: 10)
        #expect(cues.first?.text == "Hello world")
        #expect(cues.first?.kind == .speech)
    }

    @Test func noSpokenWordIsLostOn500RandomTranscripts() {
        for seed in 1...500 {
            var g = SeededGenerator(seed: UInt64(seed))
            var t = g.range(0, 2)
            var words: [SpokenWord] = []
            let pool = [
                "Okay.", "so", "we", "open", "the", "settings,", "then", "click", "Save.", "Right?", "and", "export",
            ]
            for _ in 0..<Int(g.range(1, 120)) {
                let length = g.range(0.05, 0.6)
                words.append(word(pool[Int(g.next() % UInt64(pool.count))], t, t + length))
                t += length + (g.unit() < 0.15 ? g.range(0.5, 2) : g.range(0, 0.2))
            }
            let transcript = SpeechTranscript(words: words)
            let duration = words.last!.range.end + 0.3 + g.range(0, 2)
            let spans = CaptionDrafter.spans(transcript)
            let cues = CaptionTimer.cues(spans, transcript: transcript, duration: duration)
            #expect(cues.count == spans.count, "seed \(seed)")
            for (i, cue) in cues.enumerated() {
                #expect(cue.range.duration >= CaptionCue.minimumDuration - 1e-9, "seed \(seed): short cue")
                #expect(cue.range.start >= 0 && cue.range.end <= duration + 1e-9, "seed \(seed): outside")
                if i > 0 { #expect(cues[i - 1].range.end <= cue.range.start, "seed \(seed): overlap") }
            }
            var edit = RecordingEdit(
                capture: CaptureID(), duration: duration,
                geometry: VideoGeometry(
                    pixelSize: Size2D(width: 2, height: 2), pointSize: Size2D(width: 1, height: 1), frameRate: 60))
            edit.captions = cues
            #expect(edit.normalized().captions.count == cues.count, "seed \(seed): normalized dropped a cue")
            let covered = Set(spans.flatMap { Array($0.firstWord...$0.lastWord) })
            #expect(covered == Set(words.indices), "seed \(seed): a word is in no span")
        }
    }
}
