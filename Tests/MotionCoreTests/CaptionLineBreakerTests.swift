import BugeyeCore
import Foundation
import MotionCore
import Testing

/// Spec §5.5 captionLines. The table's expected breaks were computed by hand from the score and checked with an
/// independent script (plan task 10).
@Suite struct CaptionLineBreakerTests {
    static let table: [(String, [String])] = [
        ("Click Save.", ["Click Save."]),
        ("This line is exactly forty-two characters", ["This line is exactly forty-two characters"]),
        (
            "Now we open the settings and pick a new theme for the editor.",
            ["Now we open the settings and pick", "a new theme for the editor."]
        ),
        (
            "First, open the menu, then choose Export as PDF from the list.",
            ["First, open the menu, then choose", "Export as PDF from the list."]
        ),
        (
            "Select the file you want to share with the rest of the team today.",
            ["Select the file you want to share", "with the rest of the team today."]
        ),
        (
            "We can drag the window to the second display and keep working there.",
            ["We can drag the window to the second", "display and keep working there."]
        ),
        (
            "The quick brown fox jumps over the lazy dog near the riverbank.",
            ["The quick brown fox jumps over", "the lazy dog near the riverbank."]
        ),
        (
            "Press Command S to save the document before you close the window.",
            ["Press Command S to save the document", "before you close the window."]
        ),
        (
            "If it fails, check the log; the error message tells you which step broke.",
            ["If it fails, check the log; the error", "message tells you which step broke."]
        ),
        (
            "Here is the dashboard: every chart updates as soon as new data arrives.",
            ["Here is the dashboard: every chart", "updates as soon as new data arrives."]
        ),
        (
            "Let me show you how the zoom follows the pointer across the screen.",
            ["Let me show you how the zoom follows", "the pointer across the screen."]
        ),
        (
            "Open Keynote and add a slide with a title and two bullet points.",
            ["Open Keynote and add a slide", "with a title and two bullet points."]
        ),
        (
            "Type the name of the project in the search field and press Return.",
            ["Type the name of the project", "in the search field and press Return."]
        ),
        (
            "Is this the right folder? Yes, it holds every capture from last week.",
            ["Is this the right folder? Yes,", "it holds every capture from last week."]
        ),
        (
            "Captions are short so they are easy to read on a small screen.",
            ["Captions are short so they are", "easy to read on a small screen."]
        ),
        (
            "We trim the start and the end of the recording to keep it tight.",
            ["We trim the start and the end", "of the recording to keep it tight."]
        ),
        (
            "Then I click the blue button in the top right corner of the window.",
            ["Then I click the blue button", "in the top right corner of the window."]
        ),
        (
            "It works with a Retina display and with an external 1080p monitor.",
            ["It works with a Retina display", "and with an external 1080p monitor."]
        ),
        (
            "The export runs in the background, so you can keep editing meanwhile.",
            ["The export runs in the background,", "so you can keep editing meanwhile."]
        ),
        (
            "Pick a width of four hundred and eighty pixels for the animated GIF.",
            ["Pick a width of four hundred", "and eighty pixels for the animated GIF."]
        ),
        (
            "Supercalifragilisticexpialidociousnessisticatedly long words break.",
            ["Supercalifragilisticexpialidociousnessisti", "catedly long words break."]
        ),
        (
            "Antidisestablishmentarianism-and-other-long-hyphenated-words-here are rare.",
            ["Antidisestablishmentarianism-and-other-lon", "g-hyphenated-words-here are rare."]
        ),
        (
            "Hello world, this is a test of the line breaker with commas, many commas.",
            ["Hello world, this is a test of the line", "breaker with commas, many commas."]
        ),
        (
            "One two three four five six seven eight nine ten eleven twelve.",
            ["One two three four five six seven", "eight nine ten eleven twelve."]
        ),
        (
            "Go to the Edit menu and choose Paste and Match Style for plain text.",
            ["Go to the Edit menu and choose", "Paste and Match Style for plain text."]
        ),
        (
            "Café owners love the naïve résumé of a façade designer from Zürich.",
            ["Café owners love the naïve résumé", "of a façade designer from Zürich."]
        ),
        (
            "😀 Emoji count as one character each 😀 so lines stay within limits!",
            ["😀 Emoji count as one character", "each 😀 so lines stay within limits!"]
        ),
        (
            "Short one, then a much longer second clause that keeps on going here.",
            ["Short one, then a much longer second", "clause that keeps on going here."]
        ),
        (
            "Remember: the preview shows exactly what the export will look like.",
            ["Remember: the preview shows exactly", "what the export will look like."]
        ),
        (
            "We record the screen at sixty frames a second and keep the audio in sync.",
            ["We record the screen at sixty frames", "a second and keep the audio in sync."]
        ),
    ]

    @Test func theThirtySentenceTable() {
        #expect(Self.table.count == 30)
        for (text, expected) in Self.table {
            #expect(CaptionLineBreaker.lines(text) == expected, "\(text)")
        }
    }

    @Test func everyOutputIsAtMostTwoLinesOf42() {
        for (text, _) in Self.table {
            let lines = CaptionLineBreaker.lines(text)
            #expect(lines.count <= 2)
            #expect(lines.allSatisfy { $0.count <= 42 })
        }
    }

    @Test func whitespaceIsNormalised() {
        #expect(CaptionLineBreaker.lines("  Click \n  Save  ") == ["Click Save"])
        #expect(CaptionLineBreaker.lines(" \n ").isEmpty)
    }

    @Test func eachScoreTermDecides() {
        // Balance: the two most even lines win.
        #expect(
            CaptionLineBreaker.lines("aaaa bbbb cccc dddd eeee ffff gggg hhhh iiii jjjj") == [
                "aaaa bbbb cccc dddd eeee", "ffff gggg hhhh iiii jjjj",
            ])
        // +2 when line 1 is longer: 24 / 20 (4 + 2) ties 19 / 25 (6), and the tie goes to the shorter line 1.
        #expect(
            CaptionLineBreaker.lines("aaaaaaaaa bbbbbbbbb cccc dddddddddd eeeeeeeee") == [
                "aaaaaaaaa bbbbbbbbb", "cccc dddddddddd eeeeeeeee",
            ])
        // −6 after punctuation: 21 / 32 (11 − 6) beats 30 / 23 (7 + 2).
        #expect(
            CaptionLineBreaker.lines("aaaaaaaaaaaaaaaaaaaa, bbbbbbbb cccccccccc dddddddddddd") == [
                "aaaaaaaaaaaaaaaaaaaa,", "bbbbbbbb cccccccccc dddddddddddd",
            ])
        // +8: line 1 never ends on "and" (25 / 23 would otherwise beat 21 / 27).
        #expect(
            CaptionLineBreaker.lines("We go over the bridge and into the old town again") == [
                "We go over the bridge", "and into the old town again",
            ])
    }

    @Test func charactersAreGraphemes() {
        let e = "e\u{301}"  // e + combining acute: one Character
        let text = String(repeating: e, count: 40) + " " + String(repeating: "x", count: 40)
        #expect(CaptionLineBreaker.lines(text) == [String(repeating: e, count: 40), String(repeating: "x", count: 40)])
    }

    @Test func aWordOver42CharactersIsCut() {
        let long = String(repeating: "w", count: 50)
        #expect(CaptionLineBreaker.lines(long + " end") == [String(repeating: "w", count: 42), "wwwwwwww end"])
    }

    @Test func aTooLongSecondLineEndsWithAnEllipsis() {
        let text = String(repeating: "word ", count: 30).trimmingCharacters(in: .whitespaces)
        let lines = CaptionLineBreaker.lines(text)
        #expect(lines.count == 2)
        #expect(lines[0] == String(repeating: "word ", count: 8).trimmingCharacters(in: .whitespaces))
        #expect(lines[1].count == 42)
        #expect(lines[1].hasSuffix("…"))
    }
}
