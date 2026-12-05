import Foundation
import Testing

@testable import AICore

/// claude-review of #38: a pattern that doesn't compile must flag everything (fail closed), never nothing.
@Suite struct TranscriptRedactorFailClosedTests {
    @Test func aPatternThatDoesNotCompileFlagsTheWholeText() {
        let text = "my key is hunter2"
        #expect(TranscriptRedactor.matches("(?<=unclosed", in: text) == [NSRange(location: 0, length: 17)])
        #expect(TranscriptRedactor.matches("(?<=unclosed", in: "").isEmpty)
    }
}
