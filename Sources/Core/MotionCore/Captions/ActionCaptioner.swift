import BugeyeCore

/// Action captions from clicks and shortcuts (spec §5.7, N13, Z13, Z16, plan P11). Only fixed English templates,
/// element titles, app names and key glyphs reach the text: the timeline holds no typed text (Wave 1 V4).
public enum ActionCaptioner {
    public static func cues(timeline: TimelineFile, duration: Double) -> [CaptionCue] {
        let duration = duration.isFinite ? max(0, duration) : 0
        let lines = ZoomInputs.sortedLines(timeline)
        var elements: [Int: TimelineElement] = [:]
        var withheld: Set<Int> = []
        for line in lines {
            switch line.event {
            case .element(let click, let element): elements[click] = element
            case .elementStatus(let click, .withheld): withheld.insert(click)
            default: break
            }
        }
        struct Draft {
            var start: Double
            var end: Double
            var base: String
            var text: String
            var lastEvent: Double
        }
        var drafts: [Draft] = []
        var appName: String?
        var lastApp: String?
        var suffixPending = true
        for line in lines {
            let t = Double(line.t) / 1000
            var base: String?
            switch line.event {
            case .focus(let app, let name, _, _):
                if app != lastApp {
                    suffixPending = true
                    lastApp = app
                }
                appName = name
                continue
            case .down(let id, let button, _, let clicks):
                base = clickText(
                    button: button, clicks: clicks, element: elements[id], withheld: withheld.contains(id))
            case .key(let key):
                guard key.modifiers.contains(.cmd) || key.modifiers.contains(.ctrl) else { continue }
                base = "Press " + KeyGlyphs.label(key)
            default: continue
            }
            guard let base, t >= 0, t <= duration else { continue }
            if var last = drafts.last, last.base == base, !suffixPending,
                t - last.lastEvent <= CaptionRules.actionRepeat
            {
                last.end = t + CaptionRules.actionExtend
                last.lastEvent = t
                drafts[drafts.count - 1] = last
                continue
            }
            var text = base
            if suffixPending, let appName {
                let suffixed = base + " in " + appName
                if suffixed.count <= CaptionCue.maxCharacters { text = suffixed }
            }
            suffixPending = false
            let start = max(t - CaptionRules.actionLead, 0)
            drafts.append(
                Draft(start: start, end: start + CaptionRules.actionShow, base: base, text: text, lastEvent: t))
        }
        var cues: [CaptionCue] = []
        for (i, draft) in drafts.enumerated() {
            var end = min(draft.end, duration)
            if i + 1 < drafts.count { end = min(end, drafts[i + 1].start - CaptionRules.gap) }
            guard end - draft.start >= CaptionRules.actionMinimum - 1e-9 else { continue }
            cues.append(CaptionCue(range: MediaRange(start: draft.start, end: end), text: draft.text, kind: .action))
        }
        return cues
    }

    /// A click's caption without the app (the template table), or nil.
    public static func clickText(
        button: TimelineButton, clicks: Int, element: TimelineElement?, withheld: Bool
    ) -> String? {
        let verb: String
        switch button {
        case .left: verb = clicks >= 2 ? "Double-click" : "Click"
        case .right: verb = "Right-click"
        case .other: return nil
        }
        if withheld { return verb + " the password field" }
        guard let element else { return nil }
        let name = element.title.map(CaptionText.normalised).flatMap { $0.isEmpty ? nil : cut($0) }
        let role = element.role
        let simple = button == .left && clicks < 2
        if simple, let name {
            switch role {
            case "AXMenuItem", "AXMenuBarItem": return "Choose " + name
            case "AXTab": return "Open the \(name) tab"
            case "AXRadioButton" where element.subrole == "AXTabButton": return "Open the \(name) tab"
            case "AXCheckBox", "AXSwitch": return "Toggle " + name
            case "AXPopUpButton", "AXMenuButton": return "Open the \(name) menu"
            case "AXLink": return "Open " + name
            default: break
            }
        }
        if role == "AXSearchField" || element.subrole == "AXSearchField" { return verb + " the search field" }
        if ["AXTextField", "AXTextArea", "AXComboBox"].contains(role) { return verb + " the text field" }
        return name.map { verb + " " + $0 }
    }

    /// Over 40 characters: the first 39 and "…".
    static func cut(_ name: String) -> String {
        name.count <= CaptionRules.maxNameLength ? name : String(name.prefix(CaptionRules.maxNameLength - 1)) + "…"
    }
}
