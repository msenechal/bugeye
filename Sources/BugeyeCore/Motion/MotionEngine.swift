import Foundation

// The motion seam (contracts §4.2, N8, N9): implemented by MotionCore's `Motion`, faked by `FakeMotionEngine`.

/// The image id under which a caller registers the source frame for `FrameComposing` (N8).
public enum FrameImage { public static let id = "frame" }

/// One output frame as a display list (N8). Built by `MotionEngine.composer`; all work that isn't per-frame (camera
/// path, caption layout and measuring) is done when it is built, so `displayList(at:)` is cheap and pure.
public protocol FrameComposing: Sendable {
    /// Output pixels: the source size for MP4, the GIF size for GIF.
    var outputSize: Size2D { get }
    /// The frame at source time `t`: the image `FrameImage.id` (registered at the source's pixel size) under the
    /// camera, clipped to `outputSize`, then the burned-in caption if asked for. `size` == `outputSize`.
    func displayList(at t: Double) -> DisplayList
}

public struct ComposerRequest: Sendable {
    public var edit: RecordingEdit
    public var timeline: TimelineFile?
    public var outputSize: Size2D
    public var burnCaptions: Bool
    public var measurer: any TextMeasuring
    /// The height, in pixels, of the export the burned-in captions are sized for (N21); nil = `outputSize.height`.
    /// The preview passes the MP4 export's height (the source's pixel height); exports pass nil.
    public var captionScaleHeight: Double?

    public init(
        edit: RecordingEdit, timeline: TimelineFile?, outputSize: Size2D, burnCaptions: Bool,
        measurer: any TextMeasuring, captionScaleHeight: Double? = nil
    ) {
        self.edit = edit
        self.timeline = timeline
        self.outputSize = outputSize
        self.burnCaptions = burnCaptions
        self.measurer = measurer
        self.captionScaleHeight = captionScaleHeight
    }
}

/// The motion engine (N9): pure, deterministic, implemented by MotionCore's `Motion`. Every rule is in the motion spec.
public protocol MotionEngine: Sendable {
    /// The automatic plan for the whole source (motion §5.1). Empty without clicks.
    func zoomPlan(timeline: TimelineFile, geometry: VideoGeometry, duration: Double) -> [ZoomSegment]
    /// The segment Add Zoom inserts at `t` (motion §5.4); nil when fewer than `ZoomSegment.minimumDuration` seconds are
    /// free there.
    func zoomSegment(at t: Double, in edit: RecordingEdit, timeline: TimelineFile?) -> ZoomSegment?
    /// The raw split of a transcript into captions (motion §5.5).
    func draftSpans(_ transcript: SpeechTranscript) -> [CaptionSpan]
    /// Cues timed from their words (motion §5.5), kind `.speech`. Spans must be valid for the transcript.
    func timedCues(_ spans: [CaptionSpan], transcript: SpeechTranscript, duration: Double) -> [CaptionCue]
    /// Action captions from clicks and shortcuts (motion §5.7), kind `.action`.
    func actionCaptions(timeline: TimelineFile, duration: Double) -> [CaptionCue]
    /// A cue's text in at most two lines of at most 42 characters (motion §5.5).
    func captionLines(_ text: String) -> [String]
    /// The .srt for the trimmed output (motion §5.8): times relative to the trim start, empty cues skipped.
    func subtitles(_ edit: RecordingEdit) -> String
    func composer(_ request: ComposerRequest) -> any FrameComposing
}
