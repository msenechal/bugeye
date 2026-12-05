import BugeyeCore
import Foundation
import Synchronization

/// A predictable `MotionEngine` (contracts §4.6, plan P8). Records each call.
public final class FakeMotionEngine: MotionEngine {
    public enum Call: Hashable, Sendable {
        case zoomPlan(duration: Double)
        case zoomSegment(at: Double)
        case draftSpans(words: Int)
        case timedCues(spans: Int)
        case actionCaptions(duration: Double)
        case captionLines(String)
        case subtitles
        case composer(outputSize: Size2D, burnCaptions: Bool, captionScaleHeight: Double?)
    }

    private struct State {
        var plan: [ZoomSegment] = []
        var actions: [CaptionCue] = []
        var calls: [Call] = []
    }

    private let state = Mutex(State())

    public init(plan: [ZoomSegment] = [], actions: [CaptionCue] = []) {
        state.withLock {
            $0.plan = plan
            $0.actions = actions
        }
    }

    /// What `zoomPlan` returns.
    public var plan: [ZoomSegment] {
        get { state.withLock { $0.plan } }
        set { state.withLock { $0.plan = newValue } }
    }

    /// What `actionCaptions` returns.
    public var actions: [CaptionCue] {
        get { state.withLock { $0.actions } }
        set { state.withLock { $0.actions = newValue } }
    }

    public var calls: [Call] { state.withLock { $0.calls } }

    private func record(_ call: Call) { state.withLock { $0.calls.append(call) } }

    public func zoomPlan(timeline: TimelineFile, geometry: VideoGeometry, duration: Double) -> [ZoomSegment] {
        record(.zoomPlan(duration: duration))
        return plan
    }

    /// A 3 s segment (`t…min(t + 3, duration)`), not automatic, at `geometry.defaultZoom` and the area's centre;
    /// nil within 1 s of the end.
    public func zoomSegment(at t: Double, in edit: RecordingEdit, timeline: TimelineFile?) -> ZoomSegment? {
        record(.zoomSegment(at: t))
        guard edit.duration - t >= 1 else { return nil }
        let points = edit.geometry.pointSize
        return ZoomSegment(
            range: MediaRange(start: t, end: min(t + 3, edit.duration)), scale: edit.geometry.defaultZoom,
            focus: Point2D(x: points.width / 2, y: points.height / 2), isAutomatic: false)
    }

    /// One span per 5 words; text = the words joined by spaces.
    public func draftSpans(_ transcript: SpeechTranscript) -> [CaptionSpan] {
        record(.draftSpans(words: transcript.words.count))
        return stride(from: 0, to: transcript.words.count, by: 5).map { first in
            let last = min(first + 4, transcript.words.count - 1)
            return CaptionSpan(
                firstWord: first, lastWord: last,
                text: transcript.words[first...last].map(\.text).joined(separator: " "))
        }
    }

    /// Start = the first word's start, end = the last word's end; kind `.speech`.
    public func timedCues(_ spans: [CaptionSpan], transcript: SpeechTranscript, duration: Double) -> [CaptionCue] {
        record(.timedCues(spans: spans.count))
        return spans.map { span in
            CaptionCue(
                range: MediaRange(
                    start: transcript.words[span.firstWord].range.start,
                    end: transcript.words[span.lastWord].range.end),
                text: span.text, kind: .speech)
        }
    }

    public func actionCaptions(timeline: TimelineFile, duration: Double) -> [CaptionCue] {
        record(.actionCaptions(duration: duration))
        return actions
    }

    /// Greedy wrap at 42 characters on spaces; a longer word stays whole on its own line. No line cap.
    public func captionLines(_ text: String) -> [String] {
        record(.captionLines(text))
        var lines: [String] = []
        var line = ""
        for word in text.split(separator: " ") {
            if line.isEmpty {
                line = String(word)
            } else if line.count + 1 + word.count <= CaptionCue.maxLineCharacters {
                line += " " + word
            } else {
                lines.append(line)
                line = String(word)
            }
        }
        if !line.isEmpty { lines.append(line) }
        return lines
    }

    /// One line per non-empty cue, its 1-based index ("1\n2\n"); empty without such cues (N28).
    public func subtitles(_ edit: RecordingEdit) -> String {
        record(.subtitles)
        let count = edit.captions.filter { !$0.text.isEmpty }.count
        return (0..<count).map { "\($0 + 1)\n" }.joined()
    }

    public func composer(_ request: ComposerRequest) -> any FrameComposing {
        record(
            .composer(
                outputSize: request.outputSize, burnCaptions: request.burnCaptions,
                captionScaleHeight: request.captionScaleHeight))
        return FakeFrameComposer(outputSize: request.outputSize)
    }
}

/// Draws the source frame over the whole output and nothing else; records the times asked.
public final class FakeFrameComposer: FrameComposing {
    public let outputSize: Size2D
    private let asked = Mutex<[Double]>([])

    public init(outputSize: Size2D) {
        self.outputSize = outputSize
    }

    public var times: [Double] { asked.withLock { $0 } }

    public func displayList(at t: Double) -> DisplayList {
        asked.withLock { $0.append(t) }
        return DisplayList(
            size: outputSize,
            commands: [
                .image(
                    imageID: FrameImage.id, rect: Rect2D(x: 0, y: 0, width: outputSize.width, height: outputSize.height)
                )
            ])
    }
}
