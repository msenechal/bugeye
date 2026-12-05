import BugeyeCore
import Foundation
import MotionCore
import Testing

/// Spec §5.7.
@Suite struct ActionCaptionerTests {
    static func texts(_ b: TimelineBuilder, duration: Double = 100) -> [String] {
        ActionCaptioner.cues(timeline: b.file(), duration: duration).map(\.text)
    }

    /// The caption of one click on `element` (or with `status`), with no app suffix.
    static func caption(
        _ element: TimelineElement?, status: TimelineElementStatus? = nil, button: TimelineButton = .left,
        clicks: Int = 1
    ) -> String? {
        var b = TimelineBuilder()
        b.click(1, 100, 100, button: button, clicks: clicks, element: element, status: status)
        return texts(b).first
    }

    // MARK: Every template row

    @Test func aSecureFieldIsThePasswordField() {
        #expect(Self.caption(nil, status: .withheld) == "Click the password field")
        #expect(Self.caption(nil, status: .withheld, clicks: 2) == "Double-click the password field")
        #expect(Self.caption(nil, status: .withheld, button: .right) == "Right-click the password field")
    }

    @Test func menuItemsAreChosen() {
        #expect(Self.caption(element("AXMenuItem", "Export…")) == "Choose Export…")
        #expect(Self.caption(element("AXMenuBarItem", "File")) == "Choose File")
    }

    @Test func tabsAreOpened() {
        #expect(Self.caption(element("AXRadioButton", "General", subrole: "AXTabButton")) == "Open the General tab")
        #expect(Self.caption(element("AXTab", "Advanced")) == "Open the Advanced tab")
        #expect(Self.caption(element("AXRadioButton", "Small")) == "Click Small")
    }

    @Test func checkBoxesAndSwitchesAreToggled() {
        #expect(Self.caption(element("AXCheckBox", "Show hidden files")) == "Toggle Show hidden files")
        #expect(Self.caption(element("AXSwitch", "Wi-Fi")) == "Toggle Wi-Fi")
    }

    @Test func popUpsAndMenuButtonsAreOpenedAsMenus() {
        #expect(Self.caption(element("AXPopUpButton", "Format")) == "Open the Format menu")
        #expect(Self.caption(element("AXMenuButton", "Share")) == "Open the Share menu")
    }

    @Test func linksAreOpened() {
        #expect(Self.caption(element("AXLink", "Pricing")) == "Open Pricing")
    }

    @Test func searchFields() {
        #expect(Self.caption(element("AXSearchField", nil)) == "Click the search field")
        #expect(Self.caption(element("AXTextField", nil, subrole: "AXSearchField")) == "Click the search field")
        #expect(Self.caption(element("AXSearchField", nil), clicks: 2) == "Double-click the search field")
    }

    @Test func textFields() {
        #expect(Self.caption(element("AXTextField", nil)) == "Click the text field")
        #expect(Self.caption(element("AXTextArea", nil)) == "Click the text field")
        #expect(Self.caption(element("AXComboBox", nil), button: .right) == "Right-click the text field")
    }

    @Test func anyOtherRoleWithANameUsesTheVerb() {
        #expect(Self.caption(element("AXButton", "Save")) == "Click Save")
        #expect(Self.caption(element("AXButton", "Save"), clicks: 2) == "Double-click Save")
        #expect(Self.caption(element("AXButton", "Save"), button: .right) == "Right-click Save")
        #expect(Self.caption(element("AXCell", "  Budget 2026  ")) == "Click Budget 2026")
    }

    @Test func roleFormsAreOnlyForALeftSingleClick() {
        #expect(Self.caption(element("AXMenuItem", "Copy"), button: .right) == "Right-click Copy")
        #expect(Self.caption(element("AXLink", "Pricing"), clicks: 2) == "Double-click Pricing")
        #expect(Self.caption(element("AXCheckBox", "Bold"), clicks: 3) == "Double-click Bold")
    }

    @Test func noElementOrNoNameGivesNoCaption() {
        #expect(Self.caption(nil) == nil)
        for status in [TimelineElementStatus.none, .timeout, .skipped] {
            #expect(Self.caption(nil, status: status) == nil)
        }
        #expect(Self.caption(element("AXButton", nil)) == nil)
        #expect(Self.caption(element("AXButton", "   ")) == nil)
        #expect(Self.caption(element("AXButton", "Save"), button: .other) == nil)
    }

    @Test func aNameOver40CharactersIsCut() {
        let forty = String(repeating: "n", count: 40)
        #expect(Self.caption(element("AXButton", forty)) == "Click " + forty)
        #expect(Self.caption(element("AXButton", forty + "x")) == "Click " + String(repeating: "n", count: 39) + "…")
    }

    // MARK: Shortcuts

    @Test func shortcutsArePressed() {
        var b = TimelineBuilder()
        b.key(1, "S", [.cmd])
        b.key(4, "3", [.shift, .cmd])
        b.key(7, "Return", [.ctrl, .opt, .shift, .cmd])
        b.key(10, "Space", [.cmd])
        b.key(13, "F5", [.ctrl])
        b.key(16, "Return", [])
        b.key(19, "Tab", [.shift])
        #expect(Self.texts(b) == ["Press ⌘S", "Press ⇧⌘3", "Press ⌃⌥⇧⌘↩", "Press ⌘Space", "Press ⌃F5"])
    }

    // MARK: The app

    @Test func theFirstCaptionAndTheFirstAfterAnAppChangeNameTheApp() {
        var b = TimelineBuilder()
        b.focus(0, app: "com.apple.Keynote", name: "Keynote")
        b.click(1, 10, 10, element: element("AXButton", "Save"))
        b.click(4, 10, 10, element: element("AXButton", "Open"))
        b.focus(5, app: "com.apple.Keynote", name: "Keynote")
        b.click(7, 10, 10, element: element("AXButton", "Close"))
        b.focus(8, app: "com.apple.Safari", name: "Safari")
        b.key(9, "T", [.cmd])
        b.click(12, 10, 10, element: element("AXButton", "Back"))
        #expect(
            Self.texts(b) == ["Click Save in Keynote", "Click Open", "Click Close", "Press ⌘T in Safari", "Click Back"])
    }

    @Test func withoutAnEarlierFocusLineTheFirstCaptionHasNoApp() {
        var b = TimelineBuilder()
        b.click(1, 10, 10, element: element("AXButton", "Save"))
        b.focus(2, app: "com.apple.Keynote", name: "Keynote")
        b.click(4, 10, 10, element: element("AXButton", "Open"))
        #expect(Self.texts(b) == ["Click Save", "Click Open in Keynote"])
    }

    @Test func theAppIsLeftOutWhenTheCaptionWouldPass84Characters() {
        var b = TimelineBuilder()
        b.focus(0, app: "x", name: String(repeating: "A", count: 40))
        b.click(1, 10, 10, element: element("AXPopUpButton", String(repeating: "n", count: 40)))
        #expect(Self.texts(b) == ["Open the " + String(repeating: "n", count: 40) + " menu"])
    }

    // MARK: Timing (Z16)

    @Test func aCueStartsJustBeforeItsEventAndShowsForTwoSeconds() {
        var b = TimelineBuilder()
        b.click(5, 10, 10, element: element("AXButton", "Save"))
        b.click(0.1, 10, 10, element: element("AXButton", "Open"))
        let cues = ActionCaptioner.cues(timeline: b.file(), duration: 100)
        #expect(cues.map(\.range) == [MediaRange(start: 0, end: 2), MediaRange(start: 4.8, end: 6.8)])
        #expect(cues.allSatisfy { $0.kind == .action })
    }

    @Test func theSameTextWithinTwoSecondsExtendsTheCue() {
        var b = TimelineBuilder()
        b.key(1, "Z", [.cmd])
        b.key(2.5, "Z", [.cmd])
        b.key(4, "Z", [.cmd])
        b.key(6.1, "Z", [.cmd])
        let cues = ActionCaptioner.cues(timeline: b.file(), duration: 100)
        #expect(cues.map(\.text) == ["Press ⌘Z", "Press ⌘Z"])
        #expect(abs(cues[0].range.start - 0.8) < 1e-9)
        #expect(abs(cues[0].range.end - 5.8) < 1e-9)  // 4 + 1.8, before the next start − gap (5.817)
        #expect(abs(cues[1].range.end - 7.9) < 1e-9)
    }

    @Test func onlyTheLastCueIsExtended() {
        var b = TimelineBuilder()
        b.key(1, "Z", [.cmd])
        b.key(1.8, "S", [.cmd])
        b.key(2.6, "Z", [.cmd])
        #expect(Self.texts(b) == ["Press ⌘Z", "Press ⌘S", "Press ⌘Z"])
    }

    @Test func tenClicksASecondApartAreTenCues() {
        var b = TimelineBuilder()
        for i in 0..<10 { b.click(1 + Double(i), 10, 10, element: element("AXButton", "Button \(i)")) }
        let cues = ActionCaptioner.cues(timeline: b.file(), duration: 100)
        #expect(cues.count == 10)
        for (i, cue) in cues.enumerated() {
            let click = 1 + Double(i)
            #expect(cue.range.start <= click && click - cue.range.start <= 0.2 + 1e-9)
            if i > 0 { #expect(cues[i - 1].range.end <= cue.range.start) }
        }
    }

    @Test func tenClicksAFifthApartLeaveOnlyTheLastOnTime() {
        var b = TimelineBuilder()
        for i in 0..<10 { b.click(1 + Double(i) * 0.2, 10, 10, element: element("AXButton", "Button \(i)")) }
        let cues = ActionCaptioner.cues(timeline: b.file(), duration: 100)
        #expect(cues.map(\.text) == ["Click Button 9"])
        #expect(cues.first.map { 2.8 - $0.range.start <= 0.2 + 1e-9 && $0.range.start <= 2.8 } == true)
    }

    @Test func eventsOutsideTheSourceAreIgnoredAndCuesEndByIt() {
        var b = TimelineBuilder()
        b.click(1, 10, 10, element: element("AXButton", "Save"))
        b.click(12, 10, 10, element: element("AXButton", "Late"))
        let cues = ActionCaptioner.cues(timeline: b.file(), duration: 2.5)
        #expect(cues.map(\.text) == ["Click Save"])
        #expect(cues.first?.range.end == 2.5)
    }

    // MARK: Privacy

    @Test func nothingButTemplatesTitlesAndGlyphsReachesTheText() {
        // The Wave 1 privacy timeline (TimelinePrivacyTests): a secure-field click, a text-field click (no title
        // kept), then shortcuts and named keys; here spaced a second apart so every cue survives.
        var b = TimelineBuilder()
        b.focus(0, app: "com.apple.TextEdit", name: "TextEdit")
        b.click(0, 250, 110, status: .withheld)
        b.click(
            1.5, 250, 310, element: element("AXTextField", nil, frame: Rect2D(x: 200, y: 300, width: 400, height: 24)))
        b.click(3, 250, 110, element: element("AXButton", "Sign In"))
        b.key(6, "S", [.cmd])
        b.key(7, "C", [.ctrl])
        b.key(8, "3", [.shift, .cmd])
        b.key(9, "Return", [])
        b.key(10, "Left", [])
        let texts = Self.texts(b)
        #expect(
            texts == [
                "Click the password field in TextEdit", "Click the text field", "Click Sign In", "Press ⌘S", "Press ⌃C",
                "Press ⇧⌘3",
            ])
        let allowed = [
            "Click", "the", "password", "field", "in", "TextEdit", "text", "Sign", "In", "Press", "⌘S", "⌃C", "⇧⌘3",
        ]
        for text in texts {
            for token in text.split(separator: " ") { #expect(allowed.contains(String(token)), "unexpected \(token)") }
        }
        for secret in ["hunter2", "Correct", "Horse", "Battery", "Password", "Notes"] {
            #expect(!texts.joined().contains(secret))
        }
    }
}

@Suite struct KeyGlyphsTests {
    /// Every named key with its glyph (Z21). A new `TimelineKey.namedKeys` entry fails here until it has one; the
    /// Wave 1 badge's table is `RecordingCore.KeystrokeFormatter.keySymbols`.
    static let expected: [String: String] = [
        "Return": "↩", "Enter": "⌤", "Tab": "⇥", "Delete": "⌫", "ForwardDelete": "⌦", "Escape": "⎋", "Left": "←",
        "Right": "→", "Up": "↑", "Down": "↓", "Home": "↖", "End": "↘", "PageUp": "⇞", "PageDown": "⇟", "F1": "F1",
        "F2": "F2", "F3": "F3", "F4": "F4", "F5": "F5", "F6": "F6", "F7": "F7", "F8": "F8", "F9": "F9", "F10": "F10",
        "F11": "F11", "F12": "F12",
    ]

    @Test func everyNamedKeyHasItsGlyph() {
        #expect(Set(Self.expected.keys) == TimelineKey.namedKeys)
        for name in TimelineKey.namedKeys { #expect(KeyGlyphs.glyph(name) == Self.expected[name], "\(name)") }
        #expect(KeyGlyphs.glyph("Space") == "Space")
        #expect(KeyGlyphs.glyph("S") == "S")
        #expect(KeyGlyphs.glyph("/") == "/")
    }

    @Test func modifiersComeInTheOrderCtrlOptShiftCmd() {
        #expect(KeyGlyphs.label(TimelineKey(key: "s", modifiers: [.cmd, .shift, .opt, .ctrl])!) == "⌃⌥⇧⌘S")
        #expect(KeyGlyphs.label(TimelineKey(key: "Left", modifiers: [.cmd])!) == "⌘←")
    }
}
