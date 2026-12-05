import BugeyeCore
import BugeyeFeatures
import BugeyeTestSupport
import Foundation
import RecordingCore
import Testing

@MainActor @Suite struct TimelineSessionCaptionTests {
    let transcript = SpeechTranscript(words: [SpokenWord(text: "Hello", range: MediaRange(start: 1, end: 1.5))])

    func result(_ cues: [CaptionCue], notice: CaptionNotice = .cleanedOnDevice, sent: Bool = false) -> CaptionResult {
        CaptionResult(transcript: transcript, cues: cues, origin: .onDevice, notice: notice, sentToClaude: sent)
    }

    @Test func preparationStartsOnFirstOpenAndAppliesTheResult() async throws {
        let captions = FakeCaptionPreparer(results: [result([cue(1, 3, "Hello")])])
        let fixture = try TimelineFixture(captions: captions)
        let item = try fixture.recording()
        let session = try #require(await fixture.open(item))
        #expect(await eventually { !session.isPreparing })
        #expect(captions.requests.count == 1)
        #expect(captions.requests.first?.movie == item.fileURL)
        #expect(captions.requests.first?.duration == 60)
        #expect(captions.requests.first?.timeline != nil)
        #expect(session.document.captions.map(\.text) == ["Hello"])
        #expect(session.document.captionOrigin == .onDevice)
        #expect(!session.canUndo)
        #expect(session.statusLine == "Captions cleaned up on this Mac.")
        #expect(fixture.log.lines.contains("captions onDevice 1 cues"))
        #expect(!fixture.log.lines.contains { $0.contains("Hello") })
        #expect(
            await eventually { FileManager.default.fileExists(atPath: fixture.store.transcriptURL(for: item.id).path) })
    }

    @Test func theStatusLineShowsTheSentLine() async throws {
        let captions = FakeCaptionPreparer(
            results: [result([cue(1, 3, "Hi")], notice: .claudeFellBack(.unusable), sent: true)])
        let fixture = try TimelineFixture(captions: captions)
        let session = try #require(await fixture.open(try fixture.recording()))
        #expect(await eventually { !session.isPreparing })
        #expect(
            session.statusLine
                == "Claude couldn't clean up the captions (Claude's answer couldn't be used), so this Mac did. Sent to Claude: transcript text and matching on-screen words."
        )
    }

    @Test func stagesShowWhilePreparing() async throws {
        let gate = FakeGate()
        let captions = FakeCaptionPreparer(stages: [.transcribing(fraction: 0.425)], gate: gate)
        let fixture = try TimelineFixture(captions: captions)
        let session = try #require(await fixture.open(try fixture.recording()))
        #expect(await eventually { session.statusLine == "Transcribing… 42 %" })
        #expect(!session.canRedoCaptions)
        gate.open()
        #expect(await eventually { !session.isPreparing })
        #expect(session.canRedoCaptions)
    }

    /// L8: an automatic result replaces the captions in every undo snapshot too, and isn't an undo step.
    @Test func aResultOnAnUntouchedTrackRewritesTheSnapshots() async throws {
        let gate = FakeGate()
        let captions = FakeCaptionPreparer(results: [result([cue(1, 3, "Hello")])], gate: gate)
        let fixture = try TimelineFixture(captions: captions)
        let session = try #require(await fixture.open(try fixture.recording()))
        session.addZoom(at: 30)
        gate.open()
        #expect(await eventually { !session.isPreparing })
        #expect(session.document.captions.count == 1)
        session.undo()
        #expect(session.document.zoom.isEmpty)
        #expect(session.document.captions.map(\.text) == ["Hello"])
        #expect(session.document.captionOrigin == .onDevice)
        session.redo()
        #expect(session.document.captions.map(\.text) == ["Hello"])
    }

    @Test func aResultAfterACaptionEditIsDiscarded() async throws {
        let gate = FakeGate()
        let captions = FakeCaptionPreparer(results: [result([cue(1, 3, "Hello")])], gate: gate)
        let fixture = try TimelineFixture(captions: captions)
        let session = try #require(await fixture.open(try fixture.recording()))
        session.addCaption(at: 10)
        session.commitCaptionText("Mine")
        gate.open()
        #expect(await eventually { !session.isPreparing })
        #expect(session.document.captions.map(\.text) == ["Mine"])
        #expect(
            session.statusLine
                == "Captions were ready, but you had already edited yours. Use ⋯ → Redo Captions to replace them.")
        #expect(fixture.log.lines.contains("captions discarded (edited)"))
    }

    /// L19: an Add Caption removed empty on deselect leaves no step and restores `captionsEdited`.
    @Test func aResultAfterAnEmptyAddCaptionIsApplied() async throws {
        let gate = FakeGate()
        let captions = FakeCaptionPreparer(results: [result([cue(1, 3, "Hello")])], gate: gate)
        let fixture = try TimelineFixture(captions: captions)
        let session = try #require(await fixture.open(try fixture.recording()))
        session.addCaption(at: 10)
        #expect(session.document.captionsEdited)
        session.select(nil)
        #expect(session.document.captions.isEmpty)
        #expect(!session.document.captionsEdited)
        #expect(!session.canUndo)
        gate.open()
        #expect(await eventually { !session.isPreparing })
        #expect(session.document.captions.map(\.text) == ["Hello"])
    }

    @Test func anEmptyCaptionEditedLaterIsDeletedAsAStep() async throws {
        let fixture = try TimelineFixture()
        let session = try #require(await fixture.open(try fixture.recording()))
        #expect(await eventually { !session.isPreparing })
        session.addCaption(at: 10)
        let id = try #require(session.selectedCaption?.id)
        session.beginDrag()
        session.dragCaption(id, moveTo: 20)
        session.endDrag()
        session.select(nil)
        #expect(session.document.captions.isEmpty)
        session.undo()
        #expect(session.document.captions.map(\.range.start) == [20])
    }

    @Test func closingCancelsPreparationAndALateResultChangesNothing() async throws {
        let gate = FakeGate()
        let captions = FakeCaptionPreparer(results: [result([cue(1, 3, "Hello")])], gate: gate)
        let fixture = try TimelineFixture(captions: captions)
        let item = try fixture.recording()
        let session = try #require(await fixture.open(item))
        session.windowDidClose()
        gate.open()
        try await Task.sleep(for: .milliseconds(50))
        #expect(session.document.captions.isEmpty)
        #expect(!FileManager.default.fileExists(atPath: fixture.store.transcriptURL(for: item.id).path))
    }

    @Test func redoCaptionsUsesTheCachedTranscriptReplacesEditsAndIsOneStep() async throws {
        let captions = FakeCaptionPreparer(results: [result([cue(1, 3, "First")]), result([cue(4, 6, "Second")])])
        let fixture = try TimelineFixture(captions: captions)
        let session = try #require(await fixture.open(try fixture.recording()))
        #expect(await eventually { !session.isPreparing })
        session.select(.caption(session.document.captions[0].id))
        session.commitCaptionText("Edited")
        #expect(session.document.captionsEdited)
        session.redoCaptions()
        #expect(await eventually { !session.isPreparing })
        #expect(captions.requests.last?.transcript == transcript)
        #expect(session.document.captions.map(\.text) == ["Second"])
        #expect(!session.document.captionsEdited)
        session.undo()
        #expect(session.document.captions.map(\.text) == ["Edited"])
    }

    @Test func aReopenedWindowShowsNoCaptionLine() async throws {
        let captions = FakeCaptionPreparer(results: [result([cue(1, 3, "Hello")])])
        let fixture = try TimelineFixture(captions: captions)
        let item = try fixture.recording()
        let session = try #require(await fixture.open(item))
        #expect(await eventually { !session.isPreparing })
        session.windowDidClose()
        #expect(await fixture.store.waitForIdle())
        _ = await eventually { FileManager.default.fileExists(atPath: fixture.store.editURL(for: item.id).path) }
        let reopened = try #require(await fixture.open(item))
        #expect(reopened.captionsLine == nil)
        #expect(reopened.document.captions.map(\.text) == ["Hello"])
        #expect(captions.requests.count == 1)
    }
}
