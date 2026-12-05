import BugeyeCore
import Testing

@Suite struct SpeechWordsTests {
    func r(_ start: Double, _ end: Double) -> MediaRange { MediaRange(start: start, end: end) }

    @Test func oneTokenTakesTheRunsRange() {
        let words = SpeechWords.words(from: [SpeechRun(text: "Open", range: r(0, 0.4), confidence: 0.9)])
        #expect(words == [SpokenWord(text: "Open", range: r(0, 0.4), confidence: 0.9)])
    }

    @Test func severalTokensShareTheRangeByCharacters() {
        let words = SpeechWords.words(from: [SpeechRun(text: " open settings", range: r(1, 2.2))])
        #expect(words.map(\.text) == ["open", "settings"])
        #expect(abs(words[0].range.end - 1.4) < 1e-9)  // 4 of 12 characters
        #expect(words[1].range == r(words[0].range.end, 2.2))
    }

    @Test func punctuationAndRunsWithoutARangeJoinThePreviousWord() {
        let words = SpeechWords.words(from: [
            SpeechRun(text: "Save", range: r(0, 0.5)), SpeechRun(text: ",", range: r(0.5, 0.5)),
            SpeechRun(text: " then", range: nil), SpeechRun(text: " close", range: r(1, 1.5)),
            SpeechRun(text: ".", range: nil),
        ])
        #expect(words.map(\.text) == ["Save, then", "close."])
    }

    @Test func leadingTextWithoutARangeGoesToTheNextWord() {
        let words = SpeechWords.words(from: [SpeechRun(text: "\"", range: nil), SpeechRun(text: "Hi", range: r(0, 1))])
        #expect(words.map(\.text) == ["\"Hi"])
    }

    @Test func wordsAreSortedAndMadeNonOverlapping() {
        let words = SpeechWords.words(from: [
            SpeechRun(text: "b", range: r(1, 2)), SpeechRun(text: "a", range: r(0, 1.5)),
            SpeechRun(text: "c", range: r(1.2, 1.4)),
        ])
        #expect(words.map(\.text) == ["a", "b", "c"])
        #expect(words.map(\.range) == [r(0, 1.5), r(1.5, 2), r(2, 2)])
    }

    @Test func emptyRunsGiveNothing() {
        #expect(SpeechWords.words(from: [SpeechRun(text: "  ", range: r(0, 1))]).isEmpty)
    }
}
