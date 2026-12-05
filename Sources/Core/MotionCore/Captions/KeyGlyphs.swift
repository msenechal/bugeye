import BugeyeCore

/// How action captions show shortcuts (spec §5.7, Z21): MotionCore's own copy of the Wave 1 badge's glyphs
/// (`RecordingCore.KeystrokeFormatter.keySymbols`), which MotionCore can't import.
public enum KeyGlyphs {
    public static let named: [String: String] = [
        "Return": "↩", "Enter": "⌤", "Tab": "⇥", "Delete": "⌫", "ForwardDelete": "⌦", "Escape": "⎋", "Left": "←",
        "Right": "→", "Up": "↑", "Down": "↓", "Home": "↖", "End": "↘", "PageUp": "⇞", "PageDown": "⇟",
    ]

    /// ⌃ ⌥ ⇧ ⌘, in that order.
    public static let modifiers: [TimelineModifier: String] = [.ctrl: "⌃", .opt: "⌥", .shift: "⇧", .cmd: "⌘"]

    /// A named key's glyph; `Space`, `F1`–`F12` and characters as they are.
    public static func glyph(_ key: String) -> String { named[key] ?? key }

    /// Modifier glyphs in the order ⌃ ⌥ ⇧ ⌘ with no spaces, then the key ("⇧⌘3").
    public static func label(_ key: TimelineKey) -> String {
        TimelineModifier.allCases.filter(key.modifiers.contains).map { modifiers[$0] ?? "" }.joined()
            + glyph(key.key)
    }
}
