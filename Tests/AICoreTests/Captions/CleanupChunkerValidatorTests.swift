import AICore
import BugeyeCore
import Testing

func span(_ first: Int, _ last: Int, _ text: String = "x") -> CaptionSpan {
    CaptionSpan(firstWord: first, lastWord: last, text: text)
}

@Suite struct CleanupChunkerTests {
    @Test func limits() {
        #expect(ChunkLimits.onDevice == ChunkLimits(spans: 8, words: 120))
        #expect(ChunkLimits.claude == ChunkLimits(spans: 120, words: 1500))
    }

    @Test func chunksStopAtTheSpanLimit() {
        let spans = (0..<20).map { span($0 * 5, $0 * 5 + 4) }
        let chunks = CleanupChunker.chunks(spans, limits: .onDevice)
        #expect(chunks.map(\.count) == [8, 8, 4])
        #expect(chunks.flatMap { $0 } == spans)
    }

    @Test func chunksStopAtTheWordLimit() {
        let spans = (0..<10).map { span($0 * 40, $0 * 40 + 39) }
        #expect(CleanupChunker.chunks(spans, limits: .onDevice).map(\.count) == [3, 3, 3, 1])
    }

    @Test func aSpanOverTheWordLimitIsAChunkOfItsOwn() {
        let spans = [span(0, 4), span(5, 204), span(205, 209)]
        #expect(CleanupChunker.chunks(spans, limits: .onDevice).map(\.count) == [1, 1, 1])
        #expect(CleanupChunker.chunks([], limits: .claude).isEmpty)
    }

    @Test func aChunkCarriesItsWords() {
        let transcript = SpeechTranscript(
            words: ["a", "b", "c", "d"].enumerated().map {
                SpokenWord(text: $0.element, range: MediaRange(start: Double($0.offset), end: Double($0.offset) + 0.5))
            })
        let chunk = CleanupChunker.chunk([span(1, 2)], transcript: transcript, vocabulary: ["V"])
        #expect(chunk == CleanupChunk(firstWord: 1, words: ["b", "c"], draft: [span(1, 2)], vocabulary: ["V"]))
    }
}

@Suite struct CleanupValidatorTests {
    // Words 10…29: "um so open the uh settings and click save then close the window and open the next one ok bye"
    let chunk = CleanupChunk(
        firstWord: 10,
        words: "um so open the uh settings and click save then close the window and open the next one ok bye"
            .components(separatedBy: " "),
        draft: [], vocabulary: [])

    var good: [CaptionSpan] {
        [
            span(11, 15, "So open the settings"), span(16, 22, "and click Save, then close the window"),
            span(23, 29, "and open the next one. OK, bye."),
        ]
    }

    @Test func acceptsAFaithfulAnswer() {
        #expect(CleanupValidator.isValid(good, for: chunk))
    }

    @Test func rule1SpansStayInsideInOrderWithoutOverlap() {
        #expect(!CleanupValidator.isValid([span(9, 15, "um so open the settings")] + good.dropFirst(), for: chunk))
        #expect(
            !CleanupValidator.isValid(
                Array(good.dropLast()) + [span(23, 30, "and open the next one. OK, bye.")], for: chunk))
        #expect(!CleanupValidator.isValid([good[1], good[0], good[2]], for: chunk))
        #expect(
            !CleanupValidator.isValid(
                [good[0], span(15, 22, "settings and click Save, then close the window"), good[2]], for: chunk))
        #expect(!CleanupValidator.isValid([], for: chunk))
    }

    /// `count` words "w0 w1 …" from word 0, and a faithful span over `first…last`.
    func numbered(_ count: Int) -> CleanupChunk {
        CleanupChunk(firstWord: 0, words: (0..<count).map { "w\($0)" }, draft: [], vocabulary: [])
    }

    func faithful(_ first: Int, _ last: Int) -> CaptionSpan {
        span(first, last, (first...last).map { "w\($0)" }.joined(separator: " "))
    }

    /// Final review I2: each case breaks its own rule only.
    @Test func rule2ARunOfFourIsRejectedEvenUnder15Percent() {
        let chunk = numbered(30)
        #expect(CleanupValidator.isValid([faithful(0, 9), faithful(13, 29)], for: chunk))  // a run of 3
        #expect(!CleanupValidator.isValid([faithful(0, 9), faithful(14, 29)], for: chunk))  // 4 of 30: 13 %
    }

    @Test func rule2AtMost15PercentInAll() {
        let chunk = numbered(20)
        // Three runs of 1 and 2 words: 4 of 20 = 20 %.
        #expect(!CleanupValidator.isValid([faithful(1, 5), faithful(7, 10), faithful(12, 18)], for: chunk))
        #expect(CleanupValidator.isValid([faithful(1, 5), faithful(7, 19)], for: chunk))  // 2 of 20
    }

    @Test func rule3TextIsShortOneLineAndNotEmpty() {
        #expect(!CleanupValidator.isValid([span(11, 15, "  "), good[1], good[2]], for: chunk))
        #expect(!CleanupValidator.isValid([span(11, 15, "So open\nthe settings"), good[1], good[2]], for: chunk))
        // A faithful text of 98 characters.
        let long = CleanupChunk(
            firstWord: 0, words: Array(repeating: "abcdefghij", count: 9), draft: [], vocabulary: [])
        #expect(!CleanupValidator.isValid([span(0, 8, long.words.joined(separator: " "))], for: long))
        let short = CleanupChunk(
            firstWord: 0, words: Array(repeating: "abcdefghij", count: 7), draft: [], vocabulary: [])
        #expect(CleanupValidator.isValid([span(0, 6, short.words.joined(separator: " "))], for: short))
    }

    @Test func rule4TextIsFaithfulToItsWords() {
        #expect(!CleanupValidator.isValid([span(11, 15, "Delete every file now"), good[1], good[2]], for: chunk))
    }

    @Test func rule5AtMost40WordsASpan() {
        let words = (0..<41).map { _ in "a" }
        let big = CleanupChunk(firstWord: 0, words: words, draft: [], vocabulary: [])
        // A faithful 81-character text over 41 words.
        #expect(!CleanupValidator.isValid([span(0, 40, words.joined(separator: " "))], for: big))
        let fine = CleanupChunk(firstWord: 0, words: Array(words.prefix(40)), draft: [], vocabulary: [])
        #expect(
            CleanupValidator.isValid([span(0, 39, Array(repeating: "a", count: 40).joined(separator: " "))], for: fine))
    }
}
