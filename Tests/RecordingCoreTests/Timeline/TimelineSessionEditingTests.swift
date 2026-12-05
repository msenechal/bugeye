import BugeyeCore
import BugeyeFeatures
import BugeyeTestSupport
import Foundation
import RecordingCore
import Testing

@MainActor @Suite struct TimelineSessionEditingTests {
    func opened(
        plan: [ZoomSegment] = [], timeline: Bool = true, autosaveDelay: Duration = .milliseconds(20),
        composerInterval: Duration = .milliseconds(100)
    ) async throws -> (TimelineFixture, TimelineSession) {
        let fixture = try TimelineFixture(plan: plan, autosaveDelay: autosaveDelay, composerInterval: composerInterval)
        let session = try #require(await fixture.open(try fixture.recording(timeline: timeline)))
        #expect(await eventually { !session.isPreparing })
        return (fixture, session)
    }

    @Test func eachOperationIsOneUndoStep() async throws {
        let (_, session) = try await opened()
        session.movePlayhead(to: 10)
        session.setTrimStartAtPlayhead()
        session.movePlayhead(to: 40)
        session.setTrimEndAtPlayhead()
        #expect(session.document.trim == MediaRange(start: 10, end: 40))
        session.undo()
        #expect(session.document.trim == MediaRange(start: 10, end: 60))
        session.undo()
        #expect(session.document.trim == MediaRange(start: 0, end: 60))
        #expect(!session.canUndo)
        session.redo()
        session.redo()
        #expect(session.document.trim == MediaRange(start: 10, end: 40))
        session.resetTrim()
        #expect(session.document.trim == MediaRange(start: 0, end: 60))
    }

    @Test func aDragIsOneStepAtItsEnd() async throws {
        let (_, session) = try await opened(plan: [zoom(5, 9)])
        let id = session.document.zoom[0].id
        session.beginDrag()
        session.dragZoom(id, moveTo: 20)
        session.dragZoom(id, moveTo: 30)
        #expect(session.document.zoom[0].range.start == 30)
        #expect(!session.canUndo)
        session.endDrag()
        #expect(session.document.zoom[0].isAutomatic == false)
        session.undo()
        #expect(session.document.zoom[0].range.start == 5)
        #expect(!session.canUndo)
    }

    @Test func aClickWithoutAMoveIsNoStep() async throws {
        let (_, session) = try await opened(plan: [zoom(5, 9)])
        let id = session.document.zoom[0].id
        session.select(.zoom(id))
        session.beginDrag()
        session.dragZoom(id, moveTo: 5)
        session.endDrag()
        #expect(!session.canUndo)
        #expect(session.document.zoom[0].isAutomatic)
    }

    @Test func addZoomSelectsItAndNoRoomBeeps() async throws {
        let (fixture, session) = try await opened()
        session.movePlayhead(to: 20)
        session.addZoomAtPlayhead()
        #expect(session.selectedZoom?.range == MediaRange(start: 20, end: 23))
        session.addZoom(at: 59.5)
        #expect(fixture.window(session).beeps == 1)
        #expect(session.document.zoom.count == 1)
    }

    @Test func addCaptionInsideACueBeeps() async throws {
        let (fixture, session) = try await opened()
        session.addCaption(at: 10)
        session.commitCaptionText("A")
        session.addCaption(at: 11)
        #expect(fixture.window(session).beeps == 1)
    }

    @Test func zoomInspectorOperations() async throws {
        let (_, session) = try await opened(plan: [zoom(5, 9)])
        session.select(.zoom(session.document.zoom[0].id))
        session.setZoomScale(2.5)
        session.setZoomFollowsPointer(true)
        #expect(session.selectedZoom?.scale == 2.5)
        #expect(session.selectedZoom?.followsPointer == true)
        session.beginDrag()
        session.dragFocus(to: Point2D(x: 300, y: 200))
        session.endDrag()
        #expect(session.selectedZoom?.focus == Point2D(x: 300, y: 200))
        session.deleteSelection()
        #expect(session.document.zoom.isEmpty)
        #expect(session.selection == nil)
    }

    @Test func replanRemoveAllAndDelete() async throws {
        let (fixture, session) = try await opened(plan: [zoom(5, 9), zoom(20, 24)])
        session.removeAllZooms()
        #expect(session.document.zoom.isEmpty)
        session.addZoom(at: 21)
        fixture.motion.plan = [zoom(5, 9), zoom(20, 24), zoom(40, 44)]
        session.replanZoom()
        #expect(session.document.zoom.map(\.range.start) == [5, 21, 40])
        session.removeAllCaptions()
        #expect(session.canUndo)
    }

    @Test func playbackPlaysInsideTheTrimAndStopsAtItsEnd() async throws {
        let (_, session) = try await opened()
        session.movePlayhead(to: 10)
        session.setTrimStartAtPlayhead()
        session.movePlayhead(to: 20)
        session.setTrimEndAtPlayhead()
        session.movePlayhead(to: 50)
        session.togglePlay()
        #expect(session.isPlaying)
        #expect(session.playhead == 10)
        session.playbackAdvanced(to: 15)
        #expect(session.playhead == 15)
        session.playbackAdvanced(to: 20.5)
        #expect(!session.isPlaying)
        #expect(session.playhead == 20)
        session.togglePlay()
        #expect(session.playhead == 10)
        session.togglePlay()
        #expect(!session.isPlaying)
    }

    @Test func movingThePlayheadPausesAndClamps() async throws {
        let (_, session) = try await opened()
        session.togglePlay()
        session.movePlayhead(to: 99)
        #expect(!session.isPlaying)
        #expect(session.playhead == 60)
        session.stepSeconds(-1)
        #expect(session.playhead == 59)
        session.stepFrames(-30)
        #expect(abs(session.playhead - 58) < 1e-9)
        #expect(session.transportTime == "0:58.0 / 1:00.0")
    }

    @Test func zoomNotesWithoutACaptionLine() async throws {
        let fixture = try TimelineFixture(
            captions: FakeCaptionPreparer(results: [
                CaptionResult(transcript: nil, cues: [], origin: .none, notice: .noSpeech)
            ]))
        let item = try fixture.recording(timeline: false)
        var stored = RecordingEdit(
            capture: item.id, duration: 60,
            geometry: VideoGeometry(
                pixelSize: Size2D(width: 2880, height: 1800), pointSize: Size2D(width: 1440, height: 900),
                frameRate: 30))
        stored.captionOrigin = .raw
        _ = await fixture.store.save(stored)
        let session = try #require(await fixture.open(item))
        #expect(session.statusLine == "No pointer activity was recorded, so nothing is zoomed automatically.")
        let other = try fixture.recording(name: "Recording 2.mp4")
        var storedOther = stored
        storedOther.capture = other.id
        _ = await fixture.store.save(storedOther)
        let withTimeline = try #require(await fixture.open(other))
        #expect(withTimeline.statusLine == "No clicks to zoom on. Use Add Zoom to add one.")
    }

    // MARK: Preview composer

    @Test func theComposerSizesCaptionsForTheSourceHeight() async throws {
        let (fixture, session) = try await opened()
        session.previewPixelsChanged(Size2D(width: 1000, height: 625))
        #expect(await eventually { fixture.window(session).composers.contains { $0.outputSize.width == 1000 } })
        let call = fixture.motion.calls.last { if case .composer = $0 { true } else { false } }
        #expect(
            call
                == .composer(outputSize: Size2D(width: 1000, height: 625), burnCaptions: true, captionScaleHeight: 1800)
        )
    }

    @Test func rebuildsAreThrottledAndOnlyTheNewestIsApplied() async throws {
        let (fixture, session) = try await opened(composerInterval: .milliseconds(200))
        let window = fixture.window(session)
        _ = await eventually { !window.composers.isEmpty }
        try await Task.sleep(for: .milliseconds(250))
        let before = window.composers.count
        for width in 1...20 { session.previewPixelsChanged(Size2D(width: Double(100 + width), height: 50)) }
        try await Task.sleep(for: .milliseconds(450))
        let built = window.composers.count - before
        #expect(built >= 1 && built <= 3)
        #expect(window.composers.last?.outputSize.width == 120)
    }

    @Test func aSelectedZoomWhilePausedPreviewsUnzoomed() async throws {
        let (fixture, session) = try await opened(plan: [zoom(5, 9)], composerInterval: .milliseconds(1))
        try await Task.sleep(for: .milliseconds(20))
        session.select(.zoom(session.document.zoom[0].id))
        #expect(session.showsZoomFrame)
        #expect(await eventually { fixture.spy.composerZoomCounts.last == 0 })
        try await Task.sleep(for: .milliseconds(20))
        session.togglePlay()
        #expect(!session.showsZoomFrame)
        #expect(await eventually { fixture.spy.composerZoomCounts.last == 1 })
    }

    // MARK: Autosave

    @Test func changesAreSavedAfterTheDelayAndRestored() async throws {
        let (fixture, session) = try await opened(plan: [zoom(5, 9)])
        session.movePlayhead(to: 3)
        session.setTrimStartAtPlayhead()
        #expect(await eventually { (try? Data(contentsOf: fixture.store.editURL(for: session.id))) != nil })
        let stored = await fixture.store.loadEdit(session.id)
        #expect(stored?.trim.start == 3)
    }

    @Test func aFailingSaveShowsTheLineAndIsRetriedAtTheNextChange() async throws {
        let (fixture, session) = try await opened()
        let edits = fixture.store.editURL(for: session.id).deletingLastPathComponent()
        try? FileManager.default.removeItem(at: edits)
        try Data().write(to: edits)
        session.movePlayhead(to: 3)
        session.setTrimStartAtPlayhead()
        #expect(await eventually { session.saveFailed })
        #expect(session.statusLine == "Changes couldn't be saved. Check free disk space.")
        #expect(fixture.log.lines.contains { $0.hasPrefix("save failed: ") })
        try FileManager.default.removeItem(at: edits)
        session.movePlayhead(to: 4)
        session.setTrimStartAtPlayhead()
        #expect(await eventually { !session.saveFailed })
        #expect(await fixture.store.loadEdit(session.id)?.trim.start == 4)
    }

    @Test func aFailedSaveIsRetriedAtClose() async throws {
        let (fixture, session) = try await opened(autosaveDelay: .milliseconds(10))
        let edits = fixture.store.editURL(for: session.id).deletingLastPathComponent()
        try? FileManager.default.removeItem(at: edits)
        try Data().write(to: edits)
        session.movePlayhead(to: 3)
        session.setTrimStartAtPlayhead()
        #expect(await eventually { session.saveFailed })
        try FileManager.default.removeItem(at: edits)
        session.windowDidClose()
        #expect(
            await eventually { FileManager.default.fileExists(atPath: fixture.store.editURL(for: session.id).path) })
    }

    @Test func theDebugSetReplacesTheDocumentAsOneStep() async throws {
        let (_, session) = try await opened()
        var edit = session.document
        edit.trim = MediaRange(start: 1, end: 2)
        edit.capture = CaptureID()
        session.replaceDocument(edit)
        #expect(session.document.trim == MediaRange(start: 1, end: 2))
        #expect(session.document.capture == session.id)
        session.undo()
        #expect(session.document.trim == MediaRange(start: 0, end: 60))
    }
}
