import BugeyeCore
import BugeyeFeatures
import Foundation

/// What a timeline window does for its `TimelineSession` (L14, plan P12). Every rule lives in the session; the window
/// only shows, draws and forwards input.
@MainActor
public protocol TimelineWindow: AnyObject {
    /// The first show, centred (§5.2).
    func show()
    func bringForward()
    /// Closes the window without asking; the window then calls `TimelineSession.windowDidClose()` once.
    func close()
    /// The session's state changed: redraw from it (title, lanes, status, inspector, sheet progress).
    func stateChanged()
    /// A new preview composer is ready (export's `PreviewComposition.update`).
    func updatePreview(_ composer: any FrameComposing)
    /// Window-modal: `title` / `message` / OK.
    func showAlert(title: String, message: String)
    func beep()
    /// `Stop the export?` / `The export in progress will be cancelled.` / `Stop Export`, `Keep Exporting` (default),
    /// window-modal; true for Stop Export.
    func confirmStopExport() async -> Bool
}

/// Progress for a Quick Access `Export GIF…` (§5.9): a small floating panel.
@MainActor
public protocol GifExportPanel: AnyObject {
    func setProgress(_ fraction: Double)
    /// Closes it without calling its cancel action.
    func close()
}

/// App-level prompts (§5.1's open failure, §5.9, quit).
@MainActor
public protocol TimelineAppPresenter: AnyObject {
    /// App-modal, Bugeye activated: `title` / `message` / OK.
    func showAppAlert(title: String, message: String)
    /// The same `Stop the export?` alert as the window's, app-modal; true for Stop Export.
    func confirmStopExportForQuit() async -> Bool
    /// `title` = `Export GIF — <file name>`, `summary` as the sheet's; `cancel` runs on Cancel or on closing it.
    func showGifPanel(title: String, summary: String, cancel: @escaping @MainActor () -> Void) -> any GifExportPanel
}

/// The ports and shell objects of the timeline (spec §6, L18, L29).
public struct TimelinePorts {
    public var motion: any MotionEngine
    public var captions: any CaptionPreparing
    public var exporter: any MediaExporting
    public var movieInfo: any MovieInfo
    public var measurer: any TextMeasuring
    /// The preview's render size for a view's pixel size and the source's (`PreviewComposition.renderSize`).
    public var previewSize: @Sendable (_ viewPixels: Size2D, _ source: Size2D) -> Size2D
    public var store: EditStore
    public var bus: CaptureEventBus
    public var documentWindows: DocumentWindows
    public var delivery: TimelineDelivery
    public var settings: any SettingsStore
    public var home: String
    /// Mapped to Logger category `timeline` by the wiring (N27, L29). Never given caption text.
    public var log: @Sendable (String) -> Void
    /// After a change, before the document is written (L3).
    public var autosaveDelay: Duration
    /// The preview's composer is rebuilt at most once per interval during a drag or a resize (§5.4, L22).
    public var composerInterval: Duration
    /// Loading a recording longer than this fails (§5.1 step 2).
    public var openTimeout: Duration

    public init(
        motion: any MotionEngine, captions: any CaptionPreparing, exporter: any MediaExporting,
        movieInfo: any MovieInfo, measurer: any TextMeasuring,
        previewSize: @escaping @Sendable (_ viewPixels: Size2D, _ source: Size2D) -> Size2D, store: EditStore,
        bus: CaptureEventBus, documentWindows: DocumentWindows, delivery: TimelineDelivery,
        settings: any SettingsStore, home: String, log: @escaping @Sendable (String) -> Void = { _ in },
        autosaveDelay: Duration = .seconds(1), composerInterval: Duration = .milliseconds(100),
        openTimeout: Duration = .seconds(10)
    ) {
        self.motion = motion
        self.captions = captions
        self.exporter = exporter
        self.movieInfo = movieInfo
        self.measurer = measurer
        self.previewSize = previewSize
        self.store = store
        self.bus = bus
        self.documentWindows = documentWindows
        self.delivery = delivery
        self.settings = settings
        self.home = home
        self.log = log
        self.autosaveDelay = autosaveDelay
        self.composerInterval = composerInterval
        self.openTimeout = openTimeout
    }
}

/// The export sheet's choices (§5.5).
public struct ExportChoices: Hashable, Sendable {
    public var format: TimelineSettings.Format
    public var captionExport: CaptionExport
    public var gifWidth: GifWidth
    public var gifFps: Int
    public var gifCaptions: Bool

    public init(
        format: TimelineSettings.Format, captionExport: CaptionExport = .burnedIn, gifWidth: GifWidth = .w480,
        gifFps: Int = 15, gifCaptions: Bool = false
    ) {
        self.format = format
        self.captionExport = captionExport
        self.gifWidth = gifWidth
        self.gifFps = gifFps
        self.gifCaptions = gifCaptions
    }

    public init(_ settings: TimelineSettings) {
        self.init(
            format: settings.exportFormat, captionExport: settings.captionExport, gifWidth: settings.gifWidth,
            gifFps: settings.gifFps, gifCaptions: settings.gifCaptions)
    }

    /// The format an export with these choices runs, given whether the trim has a non-empty cue (L24).
    public func exportFormat(hasCaptions: Bool) -> ExportFormat {
        switch format {
        case .mp4: .mp4(captions: hasCaptions ? captionExport : .off)
        case .gif: .gif(width: gifWidth, fps: gifFps, burnCaptions: hasCaptions && gifCaptions)
        }
    }
}

/// What the sheet shows (§5.5): the remembered choices, and whether the caption controls are disabled (L24).
public struct ExportSheetModel: Hashable, Sendable {
    public var choices: ExportChoices
    /// No non-empty cue inside the trim: the caption controls show `Off` / unchecked, disabled, with `No captions yet.`
    public var captionsDisabled: Bool
    public var sourceSize: Size2D
    public var duration: Double

    public init(choices: ExportChoices, captionsDisabled: Bool, sourceSize: Size2D, duration: Double) {
        self.choices = choices
        self.captionsDisabled = captionsDisabled
        self.sourceSize = sourceSize
        self.duration = duration
    }

    /// The MP4 caption choice the sheet shows.
    public var shownCaptionExport: CaptionExport { captionsDisabled ? .off : choices.captionExport }
    /// The GIF checkbox as the sheet shows it.
    public var shownGifCaptions: Bool { captionsDisabled ? false : choices.gifCaptions }

    /// `<w> × <h> · <duration>` or `<w> × <h> · <fps> fps · <duration>` for these choices.
    public func summary(for choices: ExportChoices) -> String {
        switch choices.format {
        case .mp4:
            return TimelineStrings.mp4Summary(size: sourceSize, duration: duration)
        case .gif:
            let size = GifPlan.budgetedSize(
                GifPlan.outputSize(source: sourceSize, width: choices.gifWidth), duration: duration, fps: choices.gifFps
            )
            return TimelineStrings.gifSummary(size: size, fps: choices.gifFps, duration: duration)
        }
    }

    /// The settings to remember after an Export with `choices`: a caption choice shown disabled stays as it was (L24).
    public func savedSettings(after choices: ExportChoices, previous: TimelineSettings) -> TimelineSettings {
        var settings = previous
        settings.exportFormat = choices.format
        settings.gifWidth = choices.gifWidth
        settings.gifFps = choices.gifFps
        if !captionsDisabled {
            settings.captionExport = choices.captionExport
            settings.gifCaptions = choices.gifCaptions
        }
        return settings
    }
}

extension RecordingEdit {
    /// A cue with text overlapping the trim (L24).
    public var hasCaptionsInTrim: Bool {
        captions.contains { cue in
            !cue.text.isEmpty && min(cue.range.end, trim.end) - max(cue.range.start, trim.start) > 1e-9
        }
    }
}

extension ExportFormat {
    /// "mp4" or "gif", for the log.
    var logName: String {
        switch self {
        case .mp4: "mp4"
        case .gif: "gif"
        }
    }
}

extension ExportError {
    /// The case's name, for the log (`export failed: <error case>`).
    var caseName: String {
        switch self {
        case .cancelled: "cancelled"
        case .sourceUnreadable: "sourceUnreadable"
        case .notEnoughSpace: "notEnoughSpace"
        case .encoderFailed: "encoderFailed"
        case .timedOut: "timedOut"
        }
    }
}
