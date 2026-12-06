import BugeyeCore
import BugeyeFeatures
import BugeyeTestSupport
import Foundation
import RecordingCore
import Synchronization
import Testing

/// Final review of #44.
@MainActor @Suite struct TimelineSessionReviewTests {
    /// I1: a close while a save is running still writes the last document.
    @Test func closingDuringASaveWritesTheLastEdit() async throws {
        let fixture = try TimelineFixture(autosaveDelay: .milliseconds(1))
        let item = try fixture.recording()
        var session: TimelineSession? = try #require(await fixture.open(item))
        #expect(await eventually { session?.isPreparing == false })
        let writing = Mutex(false)
        fixture.store.beforeRename = { _ in
            writing.withLock { $0 = true }
            Thread.sleep(forTimeInterval: 0.1)
        }
        session?.movePlayhead(to: 3)
        session?.setTrimStartAtPlayhead()
        #expect(await eventually { writing.withLock { $0 } })
        session?.movePlayhead(to: 7)
        session?.setTrimStartAtPlayhead()
        session?.windowDidClose()
        session = nil
        await fixture.sessions.finish()
        #expect(await fixture.store.waitForIdle())
        #expect(await fixture.store.loadEdit(item.id)?.trim.start == 7)
    }

    /// I2: an empty Add Caption still selected at close is removed as on deselect, so a reopen prepares captions.
    @Test func anEmptyAddCaptionAtCloseDoesNotBlockPreparation() async throws {
        let gate = FakeGate()
        let fixture = try TimelineFixture(captions: FakeCaptionPreparer(gate: gate))
        let item = try fixture.recording()
        let session = try #require(await fixture.open(item))
        session.addCaption(at: 10)
        session.windowDidClose()
        await fixture.sessions.finish()
        let stored = try #require(await fixture.store.loadEdit(item.id))
        #expect(stored.captions.isEmpty)
        #expect(!stored.captionsEdited)
        let reopened = try #require(await fixture.open(item))
        #expect(reopened.isPreparing)
        gate.open()
    }

    /// I3: quitting ends editing and closes every window once (L15).
    @Test func quittingEndsEditingOnce() async throws {
        let fixture = try TimelineFixture()
        let item = try fixture.recording()
        _ = try #require(await fixture.open(item))
        #expect(await fixture.sessions.shouldQuit())
        await fixture.sessions.finish()
        #expect(fixture.recorder.changes.filter { $0 == .editingEnded }.count == 1)
        #expect(fixture.documentWindows.openCount == 0)
        #expect(fixture.underflows == 0)
        #expect(fixture.sessions.openSessions.isEmpty)
    }

    /// M2: a close during an export reports it cancelled.
    @Test func closingDuringAnExportReportsCancelled() async throws {
        let gate = FakeGate()
        let fixture = try TimelineFixture(exporter: FakeMediaExporter(gate: gate))
        let session = try #require(await fixture.open(try fixture.recording()))
        session.export(ExportChoices(format: .mp4))
        session.windowDidClose()
        #expect(fixture.sessions.lastExport == "error: cancelled")
        gate.open()
    }

    /// M6: with no presenter to ask, quitting stops the exports instead of refusing forever.
    @Test func quittingWithoutAPresenterStops() async throws {
        let gate = FakeGate()
        let fixture = try TimelineFixture(exporter: FakeMediaExporter(gate: gate))
        let session = try #require(await fixture.open(try fixture.recording()))
        fixture.sessions.presenter = nil
        session.export(ExportChoices(format: .mp4))
        #expect(await fixture.sessions.shouldQuit())
        #expect(!session.isExporting)
        gate.open()
    }
}

/// claude-review on #47: a caption's text is committed by id, even once another block is selected.
@MainActor @Suite struct TimelineSessionCommitByIDTests {
    @Test func textIsCommittedToTheCaptionItWasTypedFor() async throws {
        let fixture = try TimelineFixture()
        let session = try #require(await fixture.open(try fixture.recording()))
        #expect(await eventually { !session.isPreparing })
        session.addCaption(at: 10)
        let first = try #require(session.selectedCaption?.id)
        session.commitCaptionText("First", for: first)
        session.addCaption(at: 20)
        let second = try #require(session.selectedCaption?.id)
        session.commitCaptionText("Second", for: second)
        session.select(.caption(first))
        session.commitCaptionText("Typed", for: second)
        #expect(session.document.captions.first { $0.id == second }?.text == "Typed")
        #expect(session.document.captions.first { $0.id == first }?.text == "First")
    }
}

/// Final review of #53: a recording still loading when Bugeye quits never opens a window.
@MainActor @Suite struct TimelineSessionsQuitWhileLoadingTests {
    @Test func aLoadFinishingDuringQuitOpensNothing() async throws {
        let gate = FakeGate()
        let fixture = try TimelineFixture(movieInfo: FakeMovieInfo(gate: gate))
        let item = try fixture.recording()
        let task = fixture.sessions.open(item)
        await fixture.sessions.finish()
        gate.open()
        await task.value
        #expect(fixture.sessions.session(item.id) == nil)
        #expect(fixture.documentWindows.openCount == 0)
        #expect(fixture.windows.isEmpty)
    }
}
