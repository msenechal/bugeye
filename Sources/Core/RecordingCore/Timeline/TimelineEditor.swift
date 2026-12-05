import BugeyeCore
import Foundation

/// What the window has selected (plan P2).
public enum TimelineSelection: Hashable, Sendable {
    case zoom(UUID)
    case caption(UUID)
}

/// A block's edge, for resizing.
public enum BlockEdge: Hashable, Sendable { case start, end }

/// The editing rules of spec §5.4. Every operation takes the document and returns it normalised (contracts N4);
/// an unknown id or a non-finite time returns the document normalised and otherwise unchanged. Neighbours are the
/// blocks just before and after in the same lane (plan P3).
public enum TimelineEditor {
    // MARK: Trim

    /// start ∈ [0, end − 0.1].
    public static func setTrimStart(_ edit: RecordingEdit, to t: Double) -> RecordingEdit {
        var edit = edit.normalized()
        guard t.isFinite else { return edit }
        edit.trim.start = clamp(t, 0, edit.trim.end - RecordingEdit.minimumTrim)
        return edit.normalized()
    }

    /// end ∈ [start + 0.1, duration].
    public static func setTrimEnd(_ edit: RecordingEdit, to t: Double) -> RecordingEdit {
        var edit = edit.normalized()
        guard t.isFinite else { return edit }
        edit.trim.end = clamp(t, edit.trim.start + RecordingEdit.minimumTrim, edit.duration)
        return edit.normalized()
    }

    /// The whole source.
    public static func resetTrim(_ edit: RecordingEdit) -> RecordingEdit {
        var edit = edit.normalized()
        edit.trim = MediaRange(start: 0, end: edit.duration)
        return edit.normalized()
    }

    // MARK: Zoom

    /// Keeps its length; stops against its neighbours and [0, duration]. Clears `isAutomatic`.
    public static func moveZoom(_ edit: RecordingEdit, id: UUID, toStart t: Double) -> RecordingEdit {
        changeZoom(edit, id: id) { edit, index in
            edit.zoom[index].range = moved(edit.zoom.map(\.range), index, to: t, duration: edit.duration)
        }
    }

    /// Start edge ∈ [previous end, end − 1]; end edge ∈ [start + 1, next start or duration]. Clears `isAutomatic`.
    public static func resizeZoom(_ edit: RecordingEdit, id: UUID, edge: BlockEdge, to t: Double) -> RecordingEdit {
        changeZoom(edit, id: id) { edit, index in
            edit.zoom[index].range = resized(
                edit.zoom.map(\.range), index, edge: edge, to: t, minimum: ZoomSegment.minimumDuration,
                duration: edit.duration)
        }
    }

    /// Snapped to the nearest of `geometry.zoomChoices` by `normalized()`. Clears `isAutomatic`.
    public static func setZoomScale(_ edit: RecordingEdit, id: UUID, scale: Double) -> RecordingEdit {
        guard scale.isFinite else { return edit.normalized() }
        return changeZoom(edit, id: id) { edit, index in edit.zoom[index].scale = scale }
    }

    /// Clears `isAutomatic`.
    public static func setZoomFollowsPointer(_ edit: RecordingEdit, id: UUID, _ follows: Bool) -> RecordingEdit {
        changeZoom(edit, id: id) { edit, index in edit.zoom[index].followsPointer = follows }
    }

    /// Clamped into the area by `normalized()`. Clears `isAutomatic`.
    public static func setZoomFocus(_ edit: RecordingEdit, id: UUID, _ focus: Point2D) -> RecordingEdit {
        guard focus.x.isFinite, focus.y.isFinite else { return edit.normalized() }
        return changeZoom(edit, id: id) { edit, index in edit.zoom[index].focus = focus }
    }

    /// `motion.zoomSegment(at:in:timeline:)`, not automatic; nil when the engine has no room there (the window
    /// beeps).
    public static func addZoom(
        _ edit: RecordingEdit, at t: Double, motion: any MotionEngine, timeline: TimelineFile?
    ) -> (edit: RecordingEdit, id: UUID)? {
        let edit = edit.normalized()
        guard t.isFinite, var segment = motion.zoomSegment(at: t, in: edit, timeline: timeline) else { return nil }
        segment.isAutomatic = false
        var result = edit
        result.zoom.append(segment)
        result = result.normalized()
        // Nil when normalising dropped it, or moved or dropped another segment (final review M1).
        let others = result.zoom.filter { $0.id != segment.id }
        guard result.zoom.contains(where: { $0.id == segment.id }), others == edit.zoom else { return nil }
        return (result, segment.id)
    }

    /// Removes every automatic segment and adds the plan's segments that don't overlap a user segment (plan P5).
    public static func replanZoom(_ edit: RecordingEdit, plan: [ZoomSegment]) -> RecordingEdit {
        var edit = edit.normalized()
        let user = edit.zoom.filter { !$0.isAutomatic }
        let planned = plan.filter { segment in
            !user.contains { overlap($0.range, segment.range) }
        }.map { segment -> ZoomSegment in
            var segment = segment
            segment.isAutomatic = true
            return segment
        }
        edit.zoom = user + planned
        return edit.normalized()
    }

    public static func removeAllZooms(_ edit: RecordingEdit) -> RecordingEdit {
        var edit = edit.normalized()
        guard !edit.zoom.isEmpty else { return edit }
        edit.zoom = []
        return edit
    }

    // MARK: Captions

    /// Keeps its length; stops against its neighbours and [0, duration]. Sets `captionsEdited`.
    public static func moveCaption(_ edit: RecordingEdit, id: UUID, toStart t: Double) -> RecordingEdit {
        changeCaption(edit, id: id) { edit, index in
            edit.captions[index].range = moved(edit.captions.map(\.range), index, to: t, duration: edit.duration)
        }
    }

    /// As zooms, with a 0.3 s minimum. Sets `captionsEdited`.
    public static func resizeCaption(_ edit: RecordingEdit, id: UUID, edge: BlockEdge, to t: Double) -> RecordingEdit {
        changeCaption(edit, id: id) { edit, index in
            edit.captions[index].range = resized(
                edit.captions.map(\.range), index, edge: edge, to: t, minimum: CaptionCue.minimumDuration,
                duration: edit.duration)
        }
    }

    /// Whitespace normalised by `normalized()`. Sets `captionsEdited`.
    public static func setCaptionText(_ edit: RecordingEdit, id: UUID, _ text: String) -> RecordingEdit {
        changeCaption(edit, id: id) { edit, index in edit.captions[index].text = text }
    }

    /// [t, t + 2], ended at the next cue's start and the source's end; nil inside a cue or with less than 0.3 s free
    /// (the window beeps). Kind `manual`, text empty. Sets `captionsEdited`.
    public static func addCaption(_ edit: RecordingEdit, at t: Double) -> (edit: RecordingEdit, id: UUID)? {
        var edit = edit.normalized()
        guard t.isFinite, t >= 0, t < edit.duration else { return nil }
        guard !edit.captions.contains(where: { $0.range.contains(t) }) else { return nil }
        let next = edit.captions.first { $0.range.start >= t }?.range.start ?? edit.duration
        let end = min(t + 2, next, edit.duration)
        guard end - t >= CaptionCue.minimumDuration - tolerance else { return nil }
        let new = CaptionCue(range: MediaRange(start: t, end: end), text: "", kind: .manual)
        edit.captions.append(new)
        edit.captionsEdited = true
        edit = edit.normalized()
        guard edit.captions.contains(where: { $0.id == new.id }) else { return nil }
        return (edit, new.id)
    }

    public static func removeAllCaptions(_ edit: RecordingEdit) -> RecordingEdit {
        var edit = edit.normalized()
        guard !edit.captions.isEmpty else { return edit }
        edit.captions = []
        edit.captionsEdited = true
        return edit
    }

    // MARK: Selection

    /// Removes the selection; a caption sets `captionsEdited`.
    public static func delete(_ edit: RecordingEdit, _ selection: TimelineSelection) -> RecordingEdit {
        var edit = edit.normalized()
        switch selection {
        case .zoom(let id):
            edit.zoom.removeAll { $0.id == id }
        case .caption(let id):
            guard edit.captions.contains(where: { $0.id == id }) else { return edit }
            edit.captions.removeAll { $0.id == id }
            edit.captionsEdited = true
        }
        return edit
    }

    public static func contains(_ edit: RecordingEdit, _ selection: TimelineSelection) -> Bool {
        switch selection {
        case .zoom(let id): edit.zoom.contains { $0.id == id }
        case .caption(let id): edit.captions.contains { $0.id == id }
        }
    }

    // MARK: Rules

    /// Matches `RecordingEdit`'s slack, so a range of exactly a minimum survives `normalized()`.
    static let tolerance = 1e-9

    private static func changeZoom(
        _ edit: RecordingEdit, id: UUID, _ change: (inout RecordingEdit, Int) -> Void
    ) -> RecordingEdit {
        var edit = edit.normalized()
        guard let index = edit.zoom.firstIndex(where: { $0.id == id }) else { return edit }
        let original = edit
        change(&edit, index)
        // Only a real change clears `isAutomatic` (final review I2): compare after normalising, flags aside.
        var result = edit.normalized()
        guard result != original else { return original }
        if let changed = result.zoom.firstIndex(where: { $0.id == id }) { result.zoom[changed].isAutomatic = false }
        return result
    }

    private static func changeCaption(
        _ edit: RecordingEdit, id: UUID, _ change: (inout RecordingEdit, Int) -> Void
    ) -> RecordingEdit {
        var edit = edit.normalized()
        guard let index = edit.captions.firstIndex(where: { $0.id == id }) else { return edit }
        let original = edit
        change(&edit, index)
        var result = edit.normalized()
        guard result != original else { return original }
        result.captionsEdited = true
        return result
    }

    /// The range at `index` moved to start at `t`, its length kept, between its neighbours and [0, duration].
    private static func moved(_ ranges: [MediaRange], _ index: Int, to t: Double, duration: Double) -> MediaRange {
        let range = ranges[index]
        guard t.isFinite else { return range }
        let (low, high) = bounds(ranges, index, duration: duration)
        let length = range.duration
        let start = max(low, min(t, high - length))
        return MediaRange(start: start, end: start + length)
    }

    private static func resized(
        _ ranges: [MediaRange], _ index: Int, edge: BlockEdge, to t: Double, minimum: Double, duration: Double
    ) -> MediaRange {
        var range = ranges[index]
        guard t.isFinite else { return range }
        let (low, high) = bounds(ranges, index, duration: duration)
        switch edge {
        case .start: range.start = max(low, min(t, range.end - minimum))
        case .end: range.end = min(high, max(t, range.start + minimum))
        }
        return range
    }

    /// The previous block's end (or 0) and the next block's start (or the duration).
    private static func bounds(_ ranges: [MediaRange], _ index: Int, duration: Double) -> (Double, Double) {
        let low = index > 0 ? ranges[index - 1].end : 0
        let high = index + 1 < ranges.count ? ranges[index + 1].start : duration
        return (low, high)
    }

    private static func overlap(_ a: MediaRange, _ b: MediaRange) -> Bool {
        min(a.end, b.end) - max(a.start, b.start) > tolerance
    }

    private static func clamp(_ value: Double, _ low: Double, _ high: Double) -> Double {
        max(low, min(value, high))
    }
}
