import BugeyeCore

/// Every string the timeline window, its sheet and Quick Access `Export GIF…` show (spec §5), character for character.
public enum TimelineStrings {
    // §5.1 Opening.
    public static let openFailedTitle = "Couldn't open this recording"
    public static let openFailedMessage = "It may have been moved, deleted or damaged."
    public static let ok = "OK"

    // §5.2 Transport bar.
    public static let playTooltip = "Play (Space)"
    public static let pauseTooltip = "Pause (Space)"
    public static let addZoom = "Add Zoom"
    public static let addZoomTooltip = "Add a zoom at the playhead (Z)"
    public static let addCaption = "Add Caption"
    public static let addCaptionTooltip = "Add a caption at the playhead (C)"
    public static let more = "⋯"
    public static let moreTooltip = "More"
    public static let export = "Export…"
    public static let exportTooltip = "Export a video or GIF (⌘E)"

    /// "0:12.4 / 1:30.0": the playhead over the source's duration.
    public static func transportTime(playhead: Double, duration: Double) -> String {
        TimelineTime.text(seconds: playhead) + " / " + TimelineTime.text(seconds: duration)
    }

    // §5.2 Lanes.
    public static let videoLane = "Video"
    public static let zoomLane = "Zoom"
    public static let captionsLane = "Captions"
    public static let emptyCaption = "(empty)"

    /// "1.25×", "2×", "2× · follow" (plan P9).
    public static func zoomLabel(scale: Double, followsPointer: Bool) -> String {
        let label = number(scale) + "×"
        return followsPointer ? label + " · follow" : label
    }

    // §5.2 Status line.
    public static let saveFailed = "Changes couldn't be saved. Check free disk space."
    public static let noTimeline = "No pointer activity was recorded, so nothing is zoomed automatically."
    public static let noClicks = "No clicks to zoom on. Use Add Zoom to add one."
    public static let captionsDiscarded =
        "Captions were ready, but you had already edited yours. Use ⋯ → Redo Captions to replace them."

    /// §5.3's stage line; `<n>` is the whole percent, truncated and clamped to 0…100.
    public static func stage(_ stage: CaptionStage) -> String {
        switch stage {
        case .readingScreen: "Reading the screen…"
        case .downloadingModel(let fraction?): "Downloading the English speech model… \(percent(fraction)) %"
        case .downloadingModel(nil): "Downloading the English speech model…"
        case .transcribing(let fraction): "Transcribing… \(percent(fraction)) %"
        case .cleaning(let fraction): "Cleaning up captions… \(percent(fraction)) %"
        }
    }

    // §5.2 Inspector.
    public static let inspectorNone = "Drag the yellow handles to trim. Click a zoom or a caption to edit it."
    public static let inspectorZoom = "Zoom"
    public static let followPointer = "Follow the pointer"
    public static let zoomHint = "Drag the yellow frame in the preview to choose where it zooms."
    public static let delete = "Delete"
    public static let captionPlaceholder = "Caption text"

    /// "17/84".
    public static func captionCounter(_ count: Int) -> String { "\(count)/\(CaptionCue.maxCharacters)" }

    /// "0:12.4 – 0:16.0".
    public static func range(_ range: MediaRange) -> String {
        TimelineTime.rangeText(start: range.start, end: range.end)
    }

    // §5.2 ⋯ menu.
    public static let replanZoom = "Re-plan Zoom"
    public static let removeAllZooms = "Remove All Zooms"
    public static let redoCaptions = "Redo Captions"
    public static let removeAllCaptions = "Remove All Captions"
    public static let resetTrim = "Reset Trim"

    // §5.5 Export sheet.
    public static let sheetTitle = "Export"
    public static let format = "Format"
    public static let mp4 = "MP4"
    public static let gif = "GIF"
    public static let captions = "Captions"
    public static let width = "Width"
    public static let frameRate = "Frame rate"
    public static let burnInCaptions = "Burn in captions"
    public static let noCaptionsYet = "No captions yet."
    public static let cancel = "Cancel"
    public static let exportButton = "Export"

    public static func captionChoice(_ choice: CaptionExport) -> String {
        switch choice {
        case .off: "Off"
        case .burnedIn: "Burned in"
        case .sidecar: ".srt file"
        }
    }

    public static func widthChoice(_ width: GifWidth) -> String {
        switch width {
        case .w480: "480 px"
        case .w720: "720 px"
        case .original: "Original"
        }
    }

    public static func fpsChoice(_ fps: Int) -> String { "\(fps) fps" }

    /// "Exporting… 42 %".
    public static func exporting(_ fraction: Double) -> String { "Exporting… \(percent(fraction)) %" }

    /// "2560 × 1440 · 01:15".
    public static func mp4Summary(size: Size2D, duration: Double) -> String {
        dimensions(size) + " · " + MediaTime.text(seconds: duration)
    }

    /// "480 × 270 · 15 fps · 00:09".
    public static func gifSummary(size: Size2D, fps: Int, duration: Double) -> String {
        dimensions(size) + " · \(fps) fps · " + MediaTime.text(seconds: duration)
    }

    // §5.5 Alerts.
    public static let exportFailedTitle = "Couldn't export"
    public static let stopExportTitle = "Stop the export?"
    public static let stopExportMessage = "The export in progress will be cancelled."
    public static let stopExport = "Stop Export"
    public static let keepExporting = "Keep Exporting"

    // §5.1, §5.9 Quick Access.
    public static let edit = "Edit"
    public static let exportGifAction = "Export GIF…"

    /// "Export GIF — <file name>".
    public static func gifPanelTitle(fileName: String) -> String { "Export GIF — " + fileName }

    // Helpers.

    /// Whole percent, truncated, clamped to 0…100; NaN reads 0.
    static func percent(_ fraction: Double) -> Int {
        guard fraction.isFinite else { return 0 }
        return Int((min(max(fraction, 0), 1) * 100 + 1e-9).rounded(.down))
    }

    /// "2", "1.5", "1.25": at most two decimals, without trailing zeros.
    static func number(_ value: Double) -> String {
        let hundredths = Int((value * 100).rounded())
        let whole = hundredths / 100
        let fraction = hundredths % 100
        if fraction == 0 { return "\(whole)" }
        if fraction % 10 == 0 { return "\(whole).\(fraction / 10)" }
        return "\(whole).\(fraction < 10 ? "0" : "")\(fraction)"
    }

    static func dimensions(_ size: Size2D) -> String {
        "\(Int(size.width.rounded())) × \(Int(size.height.rounded()))"
    }
}
