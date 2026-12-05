import BugeyeCore
import Foundation
import MotionCore
import Testing

/// PR #43 final review I1, I2, M1.
@Suite struct CaptionReviewTests {
    static func edit(_ cues: [CaptionCue], duration: Double) -> RecordingEdit {
        var edit = RecordingEdit(
            capture: CaptureID(), duration: duration,
            geometry: VideoGeometry(
                pixelSize: Size2D(width: 2, height: 2), pointSize: Size2D(width: 1, height: 1), frameRate: 60))
        edit.captions = cues
        return edit
    }

    @Test func pushedCuesNeverDriftPastTheirSpeech() {
        // I1: twenty one-word spans 0.15 s apart; pushes used to chain 1.6 s late and lose 12 cues at the end.
        let words = (0..<20).map { word("w\($0)", Double($0) * 0.15, Double($0) * 0.15 + 0.05) }
        let spans = words.indices.map { CaptionSpan(firstWord: $0, lastWord: $0, text: "w\($0)") }
        let duration = words.last!.range.end + 0.3
        let cues = CaptionTimer.cues(spans, transcript: SpeechTranscript(words: words), duration: duration)
        CaptionProperties.check(cues, words: words, spans: spans, duration: duration, tag: "chain")
    }

    @Test func noSpokenWordIsLostOn500RandomSpanLists() {
        for seed in 1...500 {
            var g = SeededGenerator(seed: UInt64(seed) &+ 99)
            var t = g.range(0, 1)
            var words: [SpokenWord] = []
            for i in 0..<Int(g.range(1, 80)) {
                let length = g.range(0.05, 0.5)
                words.append(word("w\(i)", t, t + length))
                t += length + (g.unit() < 0.1 ? g.range(0.5, 2) : g.range(0, 0.2))
            }
            var spans: [CaptionSpan] = []
            var first = 0
            while first < words.count {
                let last = min(first + Int(g.next() % 3), words.count - 1)
                spans.append(
                    CaptionSpan(
                        firstWord: first, lastWord: last, text: words[first...last].map(\.text).joined(separator: " ")))
                first = last + 1
            }
            let duration = words.last!.range.end + 0.3 + g.range(0, 1)
            let cues = CaptionTimer.cues(spans, transcript: SpeechTranscript(words: words), duration: duration)
            CaptionProperties.check(cues, words: words, spans: spans, duration: duration, tag: "seed \(seed)")
        }
    }

    @Test func theAppSurvivesOnTheFirstCueThatIsKept() {
        // I2: "Click A" is cut below 0.6 s and dropped; "Click B" is then the first caption in Keynote.
        var b = TimelineBuilder()
        b.focus(0, app: "com.apple.Keynote", name: "Keynote")
        b.click(1, 10, 10, element: element("AXButton", "A"))
        b.click(1.2, 10, 10, element: element("AXButton", "B"))
        #expect(ActionCaptioner.cues(timeline: b.file(), duration: 10).map(\.text) == ["Click B in Keynote"])
    }

    @Test func repeatsAcrossAnAppChangeAreNotMerged() {
        var b = TimelineBuilder()
        b.focus(0, app: "a", name: "A")
        b.key(1, "Z", [.cmd])
        b.focus(1.5, app: "b", name: "B")
        b.key(2, "Z", [.cmd])
        #expect(
            ActionCaptioner.cues(timeline: b.file(), duration: 10).map(\.text) == ["Press ⌘Z in A", "Press ⌘Z in B"])
    }

    @Test func aCombiningMarkAfterASpaceIsKept() {
        // M1: " \u{301}" is one Character that `isWhitespace` calls whitespace.
        let cues = CaptionTimer.cues(
            [CaptionSpan(firstWord: 0, lastWord: 0, text: "caf \u{301}e")],
            transcript: SpeechTranscript(words: [word("café", 0, 1)]), duration: 10)
        #expect(cues.first?.text.unicodeScalars.contains("\u{301}") == true)
        #expect(CaptionLineBreaker.lines("caf \u{301}e").joined().unicodeScalars.contains("\u{301}"))
    }
}

enum CaptionProperties {
    /// Cues ≥ 0.3 s, inside the source, non-overlapping, all kept by `normalized()`; every word "w<i>" is in a cue,
    /// and the cue holding a span's last word starts no later than that word's end + linger (no chained drift).
    static func check(
        _ cues: [CaptionCue], words: [SpokenWord], spans: [CaptionSpan], duration: Double, tag: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        for (i, cue) in cues.enumerated() {
            #expect(
                cue.range.duration >= CaptionCue.minimumDuration - 1e-9, "\(tag): short", sourceLocation: sourceLocation
            )
            #expect(
                cue.range.start >= 0 && cue.range.end <= duration + 1e-9, "\(tag): outside",
                sourceLocation: sourceLocation)
            if i > 0 {
                #expect(
                    cues[i - 1].range.end <= cue.range.start + 1e-9, "\(tag): overlap", sourceLocation: sourceLocation)
            }
        }
        #expect(
            CaptionReviewTests.edit(cues, duration: duration).normalized().captions.count == cues.count,
            "\(tag): normalized dropped a cue", sourceLocation: sourceLocation)
        func holder(_ i: Int) -> CaptionCue? {
            cues.first { $0.text.split(separator: " ").contains(Substring("w\(i)")) }
        }
        for i in words.indices { #expect(holder(i) != nil, "\(tag): w\(i) in no cue", sourceLocation: sourceLocation) }
        for span in spans {
            let i = span.lastWord
            let w = words[i]
            if let holder = holder(i) {
                #expect(
                    holder.range.start <= w.range.end + CaptionRules.linger + 1e-9,
                    "\(tag): w\(i) shown \(holder.range.start - w.range.end) s after it ends",
                    sourceLocation: sourceLocation)
            }
        }
    }
}
