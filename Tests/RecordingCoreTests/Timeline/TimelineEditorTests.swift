import BugeyeCore
import BugeyeTestSupport
import Foundation
import RecordingCore
import Testing

/// A 60 s, 2× document (2880 × 1800 px over 1440 × 900 pt).
func timelineDocument(duration: Double = 60) -> RecordingEdit {
    RecordingEdit(
        capture: CaptureID(), duration: duration,
        geometry: VideoGeometry(
            pixelSize: Size2D(width: 2880, height: 1800), pointSize: Size2D(width: 1440, height: 900), frameRate: 30))
}

func zoom(_ start: Double, _ end: Double, automatic: Bool = true, scale: Double = 2) -> ZoomSegment {
    ZoomSegment(
        range: MediaRange(start: start, end: end), scale: scale, focus: Point2D(x: 100, y: 100), isAutomatic: automatic)
}

func cue(_ start: Double, _ end: Double, _ text: String = "Hello", kind: CaptionCue.Kind = .speech) -> CaptionCue {
    CaptionCue(range: MediaRange(start: start, end: end), text: text, kind: kind)
}

@Suite struct TimelineEditorTrimTests {
    typealias E = TimelineEditor

    @Test func trimStartIsClampedToZeroAndTheEndMinusATenth() {
        var edit = timelineDocument()
        edit.trim = MediaRange(start: 0, end: 10)
        #expect(E.setTrimStart(edit, to: 4).trim == MediaRange(start: 4, end: 10))
        #expect(E.setTrimStart(edit, to: -3).trim.start == 0)
        #expect(abs(E.setTrimStart(edit, to: 10).trim.start - 9.9) < 1e-9)
        #expect(abs(E.setTrimStart(edit, to: 50).trim.start - 9.9) < 1e-9)
        #expect(E.setTrimStart(edit, to: 50).trim.end == 10)
    }

    @Test func trimEndIsClampedToTheStartPlusATenthAndTheDuration() {
        var edit = timelineDocument()
        edit.trim = MediaRange(start: 20, end: 60)
        #expect(E.setTrimEnd(edit, to: 30).trim == MediaRange(start: 20, end: 30))
        #expect(E.setTrimEnd(edit, to: 99).trim.end == 60)
        #expect(abs(E.setTrimEnd(edit, to: 5).trim.end - 20.1) < 1e-9)
        #expect(E.setTrimEnd(edit, to: 5).trim.start == 20)
    }

    @Test func aNonFiniteTimeChangesNothing() {
        let edit = timelineDocument()
        #expect(E.setTrimStart(edit, to: .nan) == edit.normalized())
        #expect(E.setTrimEnd(edit, to: .infinity) == edit.normalized())
    }

    @Test func resetTrimIsTheWholeSource() {
        var edit = timelineDocument()
        edit.trim = MediaRange(start: 3, end: 7)
        #expect(E.resetTrim(edit).trim == MediaRange(start: 0, end: 60))
    }
}

@Suite struct TimelineEditorZoomTests {
    typealias E = TimelineEditor

    func document() -> RecordingEdit {
        var edit = timelineDocument()
        edit.zoom = [zoom(5, 10), zoom(20, 24), zoom(40, 45)]
        return edit.normalized()
    }

    @Test func moveKeepsTheLengthAndClearsAutomatic() {
        let edit = document()
        let id = edit.zoom[1].id
        let moved = E.moveZoom(edit, id: id, toStart: 30)
        let segment = moved.zoom.first { $0.id == id }!
        #expect(segment.range == MediaRange(start: 30, end: 34))
        #expect(segment.isAutomatic == false)
        #expect(moved.zoom[0].isAutomatic && moved.zoom[2].isAutomatic)
    }

    @Test func moveStopsAgainstItsNeighbours() {
        let edit = document()
        let id = edit.zoom[1].id
        #expect(
            E.moveZoom(edit, id: id, toStart: 2).zoom.first { $0.id == id }!.range == MediaRange(start: 10, end: 14))
        #expect(
            E.moveZoom(edit, id: id, toStart: 39).zoom.first { $0.id == id }!.range == MediaRange(start: 36, end: 40))
    }

    @Test func moveStopsAtTheSourcesEnds() {
        let edit = document()
        let first = edit.zoom[0].id
        let last = edit.zoom[2].id
        #expect(
            E.moveZoom(edit, id: first, toStart: -4).zoom.first { $0.id == first }!.range
                == MediaRange(start: 0, end: 5))
        #expect(
            E.moveZoom(edit, id: last, toStart: 58).zoom.first { $0.id == last }!.range
                == MediaRange(start: 55, end: 60))
    }

    @Test func resizeStartIsBetweenThePreviousEndAndTheEndMinusOne() {
        let edit = document()
        let id = edit.zoom[1].id
        #expect(E.resizeZoom(edit, id: id, edge: .start, to: 15).zoom[1].range == MediaRange(start: 15, end: 24))
        #expect(E.resizeZoom(edit, id: id, edge: .start, to: 3).zoom[1].range == MediaRange(start: 10, end: 24))
        #expect(E.resizeZoom(edit, id: id, edge: .start, to: 30).zoom[1].range == MediaRange(start: 23, end: 24))
        #expect(E.resizeZoom(edit, id: id, edge: .start, to: 15).zoom[1].isAutomatic == false)
    }

    @Test func resizeEndIsBetweenTheStartPlusOneAndTheNextStart() {
        let edit = document()
        let id = edit.zoom[1].id
        #expect(E.resizeZoom(edit, id: id, edge: .end, to: 30).zoom[1].range == MediaRange(start: 20, end: 30))
        #expect(E.resizeZoom(edit, id: id, edge: .end, to: 50).zoom[1].range == MediaRange(start: 20, end: 40))
        #expect(E.resizeZoom(edit, id: id, edge: .end, to: 0).zoom[1].range == MediaRange(start: 20, end: 21))
        let last = edit.zoom[2].id
        #expect(E.resizeZoom(edit, id: last, edge: .end, to: 70).zoom[2].range == MediaRange(start: 40, end: 60))
    }

    @Test func scaleSnapsToAChoiceFollowAndFocusClearAutomatic() {
        let edit = document()
        let id = edit.zoom[0].id
        let scaled = E.setZoomScale(edit, id: id, scale: 2.4)
        #expect(scaled.zoom[0].scale == 2.5)
        #expect(scaled.zoom[0].isAutomatic == false)
        let following = E.setZoomFollowsPointer(edit, id: id, true)
        #expect(following.zoom[0].followsPointer)
        #expect(following.zoom[0].isAutomatic == false)
        let focused = E.setZoomFocus(edit, id: id, Point2D(x: 5000, y: -3))
        #expect(focused.zoom[0].focus == Point2D(x: 1440, y: 0))
        #expect(focused.zoom[0].isAutomatic == false)
    }

    @Test func addZoomUsesTheMotionEngineAndIsNotAutomatic() {
        let motion = FakeMotionEngine()
        let added = E.addZoom(document(), at: 30, motion: motion, timeline: nil)
        #expect(motion.calls == [.zoomSegment(at: 30)])
        let segment = added?.edit.zoom.first { $0.id == added?.id }
        #expect(segment?.range == MediaRange(start: 30, end: 33))
        #expect(segment?.isAutomatic == false)
        #expect(added?.edit.zoom.count == 4)
    }

    @Test func addZoomWithNoRoomIsNil() {
        #expect(E.addZoom(document(), at: 59.5, motion: FakeMotionEngine(), timeline: nil) == nil)
    }

    @Test func replanKeepsUserSegmentsAndAddsPlannedOnesThatDontOverlap() {
        var edit = timelineDocument()
        edit.zoom = [zoom(5, 10), zoom(20, 25, automatic: false), zoom(40, 45)]
        edit = edit.normalized()
        let plan = [zoom(0, 4), zoom(18, 22), zoom(25, 28), zoom(50, 55)]
        let replanned = E.replanZoom(edit, plan: plan)
        #expect(
            replanned.zoom.map(\.range) == [
                MediaRange(start: 0, end: 4), MediaRange(start: 20, end: 25), MediaRange(start: 25, end: 28),
                MediaRange(start: 50, end: 55),
            ])
        #expect(replanned.zoom.map(\.isAutomatic) == [true, false, true, true])
    }

    @Test func removeAllZooms() {
        #expect(E.removeAllZooms(document()).zoom.isEmpty)
    }

    @Test func deleteRemovesTheSelectedZoomOnly() {
        let edit = document()
        let deleted = E.delete(edit, .zoom(edit.zoom[1].id))
        #expect(deleted.zoom.map(\.id) == [edit.zoom[0].id, edit.zoom[2].id])
        #expect(deleted.captionsEdited == false)
    }

    @Test func anUnknownIdChangesNothing() {
        let edit = document()
        #expect(E.moveZoom(edit, id: UUID(), toStart: 30) == edit)
        #expect(E.setZoomScale(edit, id: UUID(), scale: 1.5) == edit)
    }
}

@Suite struct TimelineEditorCaptionTests {
    typealias E = TimelineEditor

    func document() -> RecordingEdit {
        var edit = timelineDocument()
        edit.captions = [cue(2, 4), cue(10, 12), cue(12.5, 15)]
        edit.captionOrigin = .onDevice
        return edit.normalized()
    }

    @Test func moveKeepsTheLengthStopsAgainstNeighboursAndMarksEdited() {
        let edit = document()
        let id = edit.captions[1].id
        let moved = E.moveCaption(edit, id: id, toStart: 6)
        #expect(moved.captions[1].range == MediaRange(start: 6, end: 8))
        #expect(moved.captionsEdited)
        #expect(E.moveCaption(edit, id: id, toStart: 11).captions[1].range == MediaRange(start: 10.5, end: 12.5))
        #expect(E.moveCaption(edit, id: id, toStart: 0).captions[1].range == MediaRange(start: 4, end: 6))
    }

    @Test func resizeHasAThreeTenthsMinimum() {
        let edit = document()
        let id = edit.captions[1].id
        let start = E.resizeCaption(edit, id: id, edge: .start, to: 11.9).captions[1].range
        #expect(abs(start.start - 11.7) < 1e-9 && start.end == 12)
        let end = E.resizeCaption(edit, id: id, edge: .end, to: 10).captions[1].range
        #expect(end.start == 10 && abs(end.end - 10.3) < 1e-9)
        #expect(E.resizeCaption(edit, id: id, edge: .end, to: 14).captions[1].range == MediaRange(start: 10, end: 12.5))
        #expect(E.resizeCaption(edit, id: id, edge: .start, to: 1).captions[1].range == MediaRange(start: 4, end: 12))
        #expect(E.resizeCaption(edit, id: id, edge: .start, to: 11).captionsEdited)
    }

    @Test func textIsNormalisedAndMarksEdited() {
        let edit = document()
        let id = edit.captions[0].id
        let changed = E.setCaptionText(edit, id: id, "  Click\n  Save  ")
        #expect(changed.captions[0].text == "Click Save")
        #expect(changed.captionsEdited)
    }

    @Test func addCaptionLastsTwoSecondsAndEndsAtTheNextCue() {
        let edit = document()
        let added = E.addCaption(edit, at: 5)
        let new = added?.edit.captions.first { $0.id == added?.id }
        #expect(new?.range == MediaRange(start: 5, end: 7))
        #expect(new?.kind == .manual)
        #expect(new?.text == "")
        #expect(added?.edit.captionsEdited == true)
        let short = E.addCaption(edit, at: 8.5)
        #expect(short?.edit.captions.first { $0.id == short?.id }?.range == MediaRange(start: 8.5, end: 10))
        let atEnd = E.addCaption(edit, at: 59)
        #expect(atEnd?.edit.captions.first { $0.id == atEnd?.id }?.range == MediaRange(start: 59, end: 60))
    }

    @Test func addCaptionInsideACueOrWithoutRoomIsNil() {
        let edit = document()
        #expect(E.addCaption(edit, at: 3) == nil)
        #expect(E.addCaption(edit, at: 12.3) == nil)
        #expect(E.addCaption(edit, at: 9.8) == nil)
        #expect(E.addCaption(edit, at: 59.8) == nil)
        #expect(E.addCaption(edit, at: .nan) == nil)
    }

    @Test func removeAllCaptionsMarksEdited() {
        let removed = E.removeAllCaptions(document())
        #expect(removed.captions.isEmpty)
        #expect(removed.captionsEdited)
    }

    @Test func deleteACaptionMarksEdited() {
        let edit = document()
        let deleted = E.delete(edit, .caption(edit.captions[0].id))
        #expect(deleted.captions.count == 2)
        #expect(deleted.captionsEdited)
    }

    @Test func containsFindsTheSelection() {
        let edit = document()
        #expect(E.contains(edit, .caption(edit.captions[0].id)))
        #expect(!E.contains(edit, .zoom(edit.captions[0].id)))
    }
}

/// Final review I2: an operation that changes nothing leaves the flags and the document alone.
@Suite struct TimelineEditorNoOpTests {
    typealias E = TimelineEditor

    @Test func noOpZoomOperationsKeepTheSegmentAutomatic() {
        var edit = timelineDocument()
        edit.zoom = [zoom(5, 10)]
        edit = edit.normalized()
        let id = edit.zoom[0].id
        #expect(E.moveZoom(edit, id: id, toStart: 5) == edit)
        #expect(E.resizeZoom(edit, id: id, edge: .end, to: 10) == edit)
        #expect(E.setZoomScale(edit, id: id, scale: 2) == edit)
        #expect(E.setZoomFollowsPointer(edit, id: id, false) == edit)
        #expect(E.setZoomFocus(edit, id: id, Point2D(x: 100, y: 100)) == edit)
    }

    @Test func noOpCaptionOperationsDontMarkEdited() {
        var edit = timelineDocument()
        edit.captions = [cue(1, 3, "Hello")]
        edit = edit.normalized()
        let id = edit.captions[0].id
        #expect(E.moveCaption(edit, id: id, toStart: 1) == edit)
        #expect(E.setCaptionText(edit, id: id, " Hello ") == edit)
        #expect(E.resizeCaption(edit, id: id, edge: .start, to: 1) == edit)
        var empty = timelineDocument().normalized()
        #expect(E.removeAllCaptions(empty) == empty)
        empty.captionsEdited = false
        #expect(E.removeAllZooms(empty) == empty)
    }

    /// Final review M1: Add Zoom never removes or moves another segment.
    @Test func addZoomThatWouldPushAnotherSegmentIsNil() {
        var edit = timelineDocument()
        edit.zoom = [zoom(5, 6, automatic: false)]
        edit = edit.normalized()
        #expect(E.addZoom(edit, at: 4, motion: FakeMotionEngine(), timeline: nil) == nil)
    }
}
