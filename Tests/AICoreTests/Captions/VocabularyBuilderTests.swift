import AICore
import BugeyeCore
import Foundation
import Testing

func testTimeline(_ lines: [TimelineLine]) -> TimelineFile {
    let header = TimelineHeader(
        take: UUID(), startedAt: Date(timeIntervalSince1970: 0),
        target: .init(
            kind: .display, display: DisplayID(1), scale: 2, window: nil,
            area: Rect2D(x: 0, y: 0, width: 1440, height: 900)),
        video: .init(width: 2880, height: 1800, fps: 30), cursorHz: 30, hasKeys: true, hasElements: true)
    return TimelineFile(header: header, lines: lines)
}

func element(_ title: String) -> TimelineEvent {
    .element(
        click: 1,
        TimelineElement(role: "AXButton", subrole: nil, title: title, frame: Rect2D(x: 0, y: 0, width: 10, height: 10))!
    )
}

@Suite struct VocabularyBuilderTests {
    @Test func termShapes() {
        #expect(
            VocabularyBuilder.terms(in: "GitHub iOS API Neo4j M3 Keynote", asTitle: false)
                == ["GitHub", "iOS", "API", "Neo4j", "M3", "Keynote"])
        #expect(VocabularyBuilder.terms(in: "the cat sat on a mat. 2026 x", asTitle: false) == [])
        #expect(
            VocabularyBuilder.terms(in: "(Neo4j), [GitHub]; \"Keynote.\" a/iOS", asTitle: false)
                == ["Neo4j", "GitHub", "Keynote", "iOS"])
        #expect(VocabularyBuilder.terms(in: String(repeating: "Ab", count: 21), asTitle: false) == [])
    }

    @Test func commonCapitalisedWordsAreNotTerms() {
        #expect(VocabularyBuilder.terms(in: "The Water People Settings", asTitle: false) == ["Settings"])
        #expect(VocabularyBuilder.terms(in: "Go Ok", asTitle: false) == [])
    }

    @Test func elementTitlesAreAlsoKeptAsPhrases() {
        #expect(
            VocabularyBuilder.terms(in: "Export Settings", asTitle: true) == ["Export", "Settings", "Export Settings"])
        #expect(VocabularyBuilder.terms(in: "one two three four five", asTitle: true) == [])
        #expect(VocabularyBuilder.terms(in: "Export", asTitle: true) == ["Export"])
    }

    @Test func rankingWeighsTitlesAndAppsThreeAndMergesSpellings() {
        let timeline = testTimeline([
            TimelineLine(t: 0, event: .focus(app: "Keynote", name: "Deck", window: nil, frame: nil)),
            TimelineLine(t: 100, event: element("GitHub")),
        ])
        let vocabulary = VocabularyBuilder.build(
            timeline: timeline, ocrLines: ["Neo4j neo4j NEO4J Neo4j", "Zebra Apple", "Github"])
        // Neo4j 4 (spelling Neo4j ×2), GitHub 3 + Github 1 = 4, Keynote 3, Apple 1, Zebra 1.
        #expect(vocabulary.terms == ["GitHub", "Neo4j", "Keynote", "Apple", "Zebra"])
    }

    @Test func localTakesTheTop100AndChunksPutSpokenTermsFirst() {
        let lines = (0..<120).map { "Term\(String(format: "%03d", $0))x" }
        let vocabulary = VocabularyBuilder.build(timeline: nil, ocrLines: lines + ["Keynote"])
        #expect(vocabulary.local.count == 100)
        let chunk = vocabulary.local(forChunk: ["open", "keynote", "now"])
        #expect(chunk.count == 30)
        #expect(chunk.first == "Keynote")
    }

    @Test func forClaudeKeepsOnlySpokenTermsFromEverySource() {
        let timeline = testTimeline([
            TimelineLine(t: 0, event: .focus(app: "Keynote", name: "x", window: nil, frame: nil)),
            TimelineLine(t: 10, event: .focus(app: "Finder", name: "x", window: nil, frame: nil)),
            TimelineLine(t: 20, event: element("Export Settings")),
            TimelineLine(t: 30, event: element("Quarterly Layoffs Draft")),
        ])
        let vocabulary = VocabularyBuilder.build(
            timeline: timeline, ocrLines: ["Neo4j Browser", "Salaries2026.xlsx", "GitHub"])
        let spoken = "so open keynote then export settings and the neo 4j browser on git hub".components(
            separatedBy: " ")
        let claude = vocabulary.forClaude(transcript: spoken)
        #expect(claude.contains("Keynote"))  // an app name that was spoken
        #expect(claude.contains("Export Settings"))  // an element title that was spoken
        #expect(claude.contains("Neo4j"))  // an OCR term that was spoken (two words joined)
        #expect(claude.contains("GitHub"))
        #expect(!claude.contains("Finder"))  // an app name never spoken
        #expect(!claude.contains("Quarterly Layoffs Draft") && !claude.contains("Layoffs"))  // a row title never spoken
        #expect(!claude.contains(where: { $0.contains("Salaries") }))  // a file name never spoken
    }

    @Test func forClaudeDropsFlaggedTermsAndShortTerms() {
        let vocabulary = ScreenVocabulary(terms: ["ghp_1234567890abcdefghij", "iOS", "Keynote"])
        let claude = vocabulary.forClaude(transcript: ["ghp_1234567890abcdefghij", "ios", "keynote"])
        #expect(claude == ["Keynote"])
    }

    @Test func fuzzyMatchingAllowsOneEditPerFourCharacters() {
        let vocabulary = ScreenVocabulary(terms: ["Keynote", "Kubernetes"])
        #expect(vocabulary.forClaude(transcript: ["keynot"]) == ["Keynote"])
        #expect(vocabulary.forClaude(transcript: ["kubernetis"]) == ["Kubernetes"])
        #expect(vocabulary.forClaude(transcript: ["keyboard"]) == [])
    }

    @Test func keyframesWithoutATimelineAreTwelveEvenlySpaced() {
        let times = VocabularyBuilder.keyframeTimes(timeline: nil, duration: 24)
        #expect(times == (0..<12).map { 1 + Double($0) * 2 })
    }

    @Test func keyframesStartAtHalfASecondAndFollowFocusChanges() {
        let timeline = testTimeline([
            TimelineLine(t: 2000, event: .focus(app: "Keynote", name: "x", window: nil, frame: nil)),
            TimelineLine(t: 9800, event: .focus(app: "Finder", name: "x", window: nil, frame: nil)),
        ])
        let times = VocabularyBuilder.keyframeTimes(timeline: timeline, duration: 10)
        #expect(times.count == 12)  // 0.5, 2.5, then 10 evenly spaced; 10.3 is past the end
        #expect(times.contains(0.5) && times.contains(2.5))
        #expect(times == times.sorted())
        #expect(times.allSatisfy { $0 < 10 })
        #expect(VocabularyBuilder.keyframeTimes(timeline: timeline, duration: 0) == [])
    }
}
