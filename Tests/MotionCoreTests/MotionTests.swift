import BugeyeCore
import BugeyeTestSupport
import Foundation
import MotionCore
import Testing

/// `Motion` conforms to `MotionEngine` and each method is the function behind it (spec §7).
@Suite struct MotionTests {
    static let engine: any MotionEngine = Motion()

    @Test func zoomPlanIsThePlanner() {
        let f = ZoomFixtures.clickBurst()
        let plan = Self.engine.zoomPlan(timeline: f.timeline, geometry: f.geometry, duration: f.duration)
        let direct = ZoomPlanner.plan(timeline: f.timeline, geometry: f.geometry, duration: f.duration)
        #expect(plan.map(GoldenSegment.init) == direct.map(GoldenSegment.init))
        #expect(plan.count == 1)
    }

    @Test func zoomSegmentIsAddZoom() {
        let edit = RecordingEdit(capture: CaptureID(), duration: 20, geometry: AddZoomTests.geometry)
        let added = Self.engine.zoomSegment(at: 2, in: edit, timeline: nil)
        #expect(added?.range == MediaRange(start: 2, end: 5))
        #expect(added?.isAutomatic == false)
    }

    @Test func draftSpansIsTheDrafter() {
        let transcript = SpeechTranscript(words: [word("Hello", 0, 0.4), word("world", 1.1, 1.5)])
        #expect(Self.engine.draftSpans(transcript) == CaptionDrafter.spans(transcript))
        #expect(Self.engine.draftSpans(transcript).count == 2)
    }

    @Test func timedCuesIsTheTimer() {
        let transcript = SpeechTranscript(words: [word("Hi", 1, 1.2)])
        let cues = Self.engine.timedCues(
            [CaptionSpan(firstWord: 0, lastWord: 0, text: "Hi")], transcript: transcript, duration: 10)
        #expect(cues.map(\.range) == [MediaRange(start: 1, end: 2)])
        #expect(cues.map(\.kind) == [.speech])
    }

    @Test func actionCaptionsIsTheCaptioner() {
        var b = TimelineBuilder()
        b.key(1, "S", [.cmd])
        #expect(Self.engine.actionCaptions(timeline: b.file(), duration: 10).map(\.text) == ["Press ⌘S"])
    }

    @Test func captionLinesIsTheLineBreaker() {
        #expect(
            Self.engine.captionLines("Now we open the settings and pick a new theme for the editor.") == [
                "Now we open the settings and pick", "a new theme for the editor.",
            ])
    }

    @Test func subtitlesIsTheWriter() {
        var edit = RecordingEdit(capture: CaptureID(), duration: 10, geometry: AddZoomTests.geometry)
        edit.captions = [CaptionCue(range: MediaRange(start: 1, end: 2), text: "One.", kind: .speech)]
        #expect(Self.engine.subtitles(edit) == "1\n00:00:01,000 --> 00:00:02,000\nOne.\n")
    }

    @Test func composerIsTheFrameComposer() {
        let edit = RecordingEdit(capture: CaptureID(), duration: 10, geometry: AddZoomTests.geometry)
        let composer = Self.engine.composer(
            ComposerRequest(
                edit: edit, timeline: nil, outputSize: Size2D(width: 1440, height: 900), burnCaptions: false,
                measurer: FakeTextMeasurer()))
        #expect(composer is FrameComposer)
        #expect(composer.outputSize == Size2D(width: 1440, height: 900))
        #expect(composer.displayList(at: 1).commands.count == 4)
    }

    @Test func followingUsesTheTimeline() {
        var b = TimelineBuilder()
        b.move(0, 720, 450)
        b.glide(3, 3.5, from: Point2D(x: 720, y: 450), to: Point2D(x: 1300, y: 450))
        var edit = RecordingEdit(capture: CaptureID(), duration: 10, geometry: b.geometry)
        edit.zoom = [
            ZoomSegment(
                range: MediaRange(start: 1, end: 9), scale: 2, focus: Point2D(x: 720, y: 450), followsPointer: true,
                isAutomatic: true)
        ]
        let request = ComposerRequest(
            edit: edit, timeline: b.file(), outputSize: Size2D(width: 2880, height: 1800), burnCaptions: false,
            measurer: FakeTextMeasurer())
        let fixed = ComposerRequest(
            edit: edit, timeline: nil, outputSize: Size2D(width: 2880, height: 1800), burnCaptions: false,
            measurer: FakeTextMeasurer())
        #expect(Self.engine.composer(request).displayList(at: 5) != Self.engine.composer(fixed).displayList(at: 5))
    }
}
