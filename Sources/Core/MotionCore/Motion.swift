import BugeyeCore

/// The motion engine (contracts §4.2, N9): pure and deterministic. Each method is the spec's function.
public struct Motion: MotionEngine {
    public init() {}

    /// §5.1.
    public func zoomPlan(timeline: TimelineFile, geometry: VideoGeometry, duration: Double) -> [ZoomSegment] {
        ZoomPlanner.plan(timeline: timeline, geometry: geometry, duration: duration)
    }

    /// §5.4.
    public func zoomSegment(at t: Double, in edit: RecordingEdit, timeline: TimelineFile?) -> ZoomSegment? {
        ZoomPlanner.addZoom(at: t, in: edit, timeline: timeline)
    }

    /// §5.5 draftSpans.
    public func draftSpans(_ transcript: SpeechTranscript) -> [CaptionSpan] { CaptionDrafter.spans(transcript) }

    /// §5.5 timedCues.
    public func timedCues(_ spans: [CaptionSpan], transcript: SpeechTranscript, duration: Double) -> [CaptionCue] {
        CaptionTimer.cues(spans, transcript: transcript, duration: duration)
    }

    /// §5.7.
    public func actionCaptions(timeline: TimelineFile, duration: Double) -> [CaptionCue] {
        ActionCaptioner.cues(timeline: timeline, duration: duration)
    }

    /// §5.5 captionLines.
    public func captionLines(_ text: String) -> [String] { CaptionLineBreaker.lines(text) }

    /// §5.8.
    public func subtitles(_ edit: RecordingEdit) -> String { SubtitleWriter.subtitles(edit) }

    /// §5.6.
    public func composer(_ request: ComposerRequest) -> any FrameComposing { FrameComposer(request: request) }
}
