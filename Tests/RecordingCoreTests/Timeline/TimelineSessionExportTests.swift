import BugeyeCore
import BugeyeFeatures
import BugeyeTestSupport
import Foundation
import RecordingCore
import Testing

@MainActor @Suite struct TimelineSessionExportTests {
    func opened(
        exporter: FakeMediaExporter = FakeMediaExporter(), cues: [CaptionCue] = []
    ) async throws -> (TimelineFixture, TimelineSession, CaptureItem) {
        let captions = FakeCaptionPreparer(
            results: [CaptionResult(transcript: nil, cues: cues, origin: .onDevice, notice: .cleanedOnDevice)])
        let fixture = try TimelineFixture(captions: captions, exporter: exporter)
        let item = try fixture.recording()
        let session = try #require(await fixture.open(item))
        #expect(await eventually { !session.isPreparing })
        return (fixture, session, item)
    }

    func exported(_ fixture: TimelineFixture) async -> CaptureItem? {
        _ = await eventually { fixture.recorder.events.contains { $0.change == .created && $0.origin == "timeline" } }
        return fixture.recorder.events.last { $0.change == .created && $0.origin == "timeline" }?.item
    }

    @Test func theSheetDefaultsToBurnedInWithCaptions() async throws {
        let (_, session, _) = try await opened(cues: [cue(1, 3, "Hello")])
        let sheet = session.exportSheet()
        #expect(sheet.choices.format == .mp4)
        #expect(!sheet.captionsDisabled)
        #expect(sheet.shownCaptionExport == .burnedIn)
        #expect(sheet.summary(for: sheet.choices) == "2880 × 1800 · 01:00")
        var gif = sheet.choices
        gif.format = .gif
        #expect(sheet.summary(for: gif) == "480 × 300 · 15 fps · 01:00")
    }

    @Test func withoutCaptionsTheSheetShowsOffDisabledAndExportsOffLeavingTheChoice() async throws {
        let exporter = FakeMediaExporter()
        let (fixture, session, _) = try await opened(exporter: exporter, cues: [cue(1, 3, "")])
        let sheet = session.exportSheet()
        #expect(sheet.captionsDisabled)
        #expect(sheet.shownCaptionExport == .off)
        #expect(!sheet.shownGifCaptions)
        session.export(ExportChoices(format: .mp4, captionExport: .sidecar))
        _ = await exported(fixture)
        #expect(exporter.jobs.first?.format == .mp4(captions: .off))
        #expect(exporter.jobs.first?.subtitles == nil)
        #expect(TimelineSettings.load(from: fixture.settings).captionExport == .burnedIn)
    }

    @Test func cuesOutsideTheTrimCountAsNone() async throws {
        let (_, session, _) = try await opened(cues: [cue(1, 3, "Hello")])
        session.movePlayhead(to: 10)
        session.setTrimStartAtPlayhead()
        #expect(session.exportSheet().captionsDisabled)
    }

    @Test func anMP4ExportIsDeliveredAsANewCaptureWithTheSourcesProvenance() async throws {
        let exporter = FakeMediaExporter()
        let (fixture, session, item) = try await opened(exporter: exporter, cues: [cue(1, 3, "Hello")])
        session.movePlayhead(to: 10)
        session.setTrimEndAtPlayhead()
        session.export(ExportChoices(format: .mp4, captionExport: .sidecar))
        #expect(session.isExporting)
        let delivered = try #require(await exported(fixture))
        let job = try #require(exporter.jobs.first)
        #expect(job.stem == "Recording 1 (edited)")
        #expect(job.edit.trim == MediaRange(start: 0, end: 10))
        #expect(job.format == .mp4(captions: .sidecar))
        #expect(job.subtitles == "1\n")
        #expect(job.workFolder.lastPathComponent.hasPrefix("Export-"))
        #expect(delivered.fileURL.lastPathComponent == "Recording 1 (edited).mp4")
        #expect(delivered.id != item.id)
        #expect(
            try fixture.metadata.value(CaptureFileWriter.identityAttribute, at: delivered.fileURL)
                == Data(delivered.id.description.utf8))
        #expect(
            try fixture.metadata.value("dev.msenechal.bugeye.provenance", at: delivered.fileURL) == Data("app".utf8))
        #expect(
            FileManager.default.fileExists(atPath: fixture.save.appendingPathComponent("Recording 1 (edited).srt").path)
        )
        #expect(await eventually { !FileManager.default.fileExists(atPath: job.workFolder.path) })
        #expect(await eventually { !session.isExporting })
        #expect(fixture.sessions.lastExport == "Recording 1 (edited).mp4")
        #expect(fixture.log.lines.contains("export mp4 started"))
        #expect(fixture.log.lines.contains("delivered Recording 1 (edited).mp4"))
        #expect(TimelineSettings.load(from: fixture.settings).captionExport == .sidecar)
        #expect(fixture.sessions.session(item.id) != nil)
    }

    @Test func theExportComposerBurnsAsChosenAtTheExportSize() async throws {
        let exporter = FakeMediaExporter()
        let (fixture, session, _) = try await opened(exporter: exporter, cues: [cue(1, 3, "Hello")])
        session.export(ExportChoices(format: .gif, gifWidth: .w720, gifFps: 24, gifCaptions: true))
        _ = await exported(fixture)
        let job = try #require(exporter.jobs.first)
        #expect(job.format == .gif(width: .w720, fps: 24, burnCaptions: true))
        #expect(job.stem == "Recording 1")
        _ = job.composer(Size2D(width: 720, height: 450))
        #expect(
            fixture.motion.calls.last
                == .composer(outputSize: Size2D(width: 720, height: 450), burnCaptions: true, captionScaleHeight: nil))
        let settings = TimelineSettings.load(from: fixture.settings)
        #expect(
            settings.exportFormat == .gif && settings.gifWidth == .w720 && settings.gifFps == 24 && settings.gifCaptions
        )
    }

    @Test func progressIsShownAndCancelDeliversNothing() async throws {
        let gate = FakeGate()
        let (fixture, session, _) = try await opened(exporter: FakeMediaExporter(gate: gate))
        session.export(ExportChoices(format: .mp4))
        #expect(session.exportProgress == 0)
        session.export(ExportChoices(format: .gif))
        #expect(await eventually { gate.waiting == 1 })
        session.cancelExport()
        #expect(!session.isExporting)
        gate.open()
        try await Task.sleep(for: .milliseconds(50))
        #expect(!fixture.recorder.events.contains { $0.change == .created && $0.origin == "timeline" })
        #expect(fixture.sessions.lastExport == "error: cancelled")
    }

    @Test func aFailureShowsTheAlertWithItsDescription() async throws {
        let (fixture, session, _) = try await opened(exporter: FakeMediaExporter(failure: .encoderFailed))
        session.export(ExportChoices(format: .mp4))
        #expect(await eventually { !fixture.window(session).alerts.isEmpty })
        #expect(fixture.window(session).alerts.first?.title == "Couldn't export")
        #expect(fixture.window(session).alerts.first?.message == "The video couldn't be encoded.")
        #expect(fixture.log.lines.contains("export failed: encoderFailed"))
        #expect(!session.isExporting)
        #expect(fixture.sessions.lastExport == "error: The video couldn't be encoded.")
    }

    @Test func closingDuringAnExportAsksAndKeepExportingKeepsIt() async throws {
        let gate = FakeGate()
        let (fixture, session, _) = try await opened(exporter: FakeMediaExporter(gate: gate))
        session.export(ExportChoices(format: .mp4))
        fixture.window(session).stopAnswer = false
        #expect(await session.shouldClose() == false)
        #expect(session.isExporting)
        fixture.window(session).stopAnswer = true
        #expect(await session.shouldClose())
        #expect(!session.isExporting)
        #expect(fixture.window(session).stopAsked == 2)
        gate.open()
    }

    @Test func quittingDuringAnExportAsksOnce() async throws {
        let gate = FakeGate()
        let (fixture, session, _) = try await opened(exporter: FakeMediaExporter(gate: gate))
        #expect(await fixture.sessions.shouldQuit())
        #expect(fixture.presenter.quitAsked == 0)
        session.export(ExportChoices(format: .mp4))
        fixture.presenter.quitAnswer = false
        #expect(await fixture.sessions.shouldQuit() == false)
        #expect(session.isExporting)
        fixture.presenter.quitAnswer = true
        #expect(await fixture.sessions.shouldQuit())
        #expect(!session.isExporting)
        #expect(fixture.presenter.quitAsked == 2)
        gate.open()
    }

    @Test func deletedDuringAnExportCancelsItAndClosesOnce() async throws {
        let gate = FakeGate()
        let (fixture, session, item) = try await opened(exporter: FakeMediaExporter(gate: gate))
        session.export(ExportChoices(format: .mp4))
        fixture.bus.publish(CaptureEvent(change: .deleted, item: item, origin: "quickAccess"))
        gate.open()
        try await Task.sleep(for: .milliseconds(50))
        #expect(!fixture.recorder.events.contains { $0.change == .created && $0.origin == "timeline" })
        #expect(fixture.recorder.changes.filter { $0 == .editingEnded }.count == 1)
        #expect(fixture.documentWindows.openCount == 0)
    }

    @Test func theExportUsesTheDocumentAsItWasAtExport() async throws {
        let gate = FakeGate()
        let exporter = FakeMediaExporter(gate: gate)
        let (_, session, _) = try await opened(exporter: exporter)
        session.export(ExportChoices(format: .mp4))
        session.movePlayhead(to: 5)
        session.setTrimEndAtPlayhead()
        #expect(await eventually { gate.waiting == 1 })
        #expect(exporter.jobs.first?.edit.trim == MediaRange(start: 0, end: 60))
        gate.open()
    }

    @Test func finishWritesPendingSaves() async throws {
        let fixture = try TimelineFixture(autosaveDelay: .seconds(30))
        let session = try #require(await fixture.open(try fixture.recording()))
        #expect(await eventually { !session.isPreparing })
        session.movePlayhead(to: 3)
        session.setTrimStartAtPlayhead()
        await fixture.sessions.finish()
        #expect(await fixture.store.loadEdit(session.id)?.trim.start == 3)
    }

    @Test func staleExportFoldersAreRemoved() async throws {
        let fixture = try TimelineFixture()
        let stale = CaptureFolders.temp(home: fixture.home.url.path).appendingPathComponent("Export-X")
        try FileManager.default.createDirectory(at: stale, withIntermediateDirectories: true)
        await fixture.sessions.removeStaleExportFolders(now: Date().addingTimeInterval(48 * 3600))
        #expect(!FileManager.default.fileExists(atPath: stale.path))
    }
}

@MainActor @Suite struct QuickGifExportTests {
    func fixture(
        exporter: FakeMediaExporter = FakeMediaExporter(), plan: [ZoomSegment] = [zoom(5, 9)]
    ) throws -> TimelineFixture {
        try TimelineFixture(plan: plan, exporter: exporter)
    }

    func delivered(_ fixture: TimelineFixture) -> CaptureItem? {
        fixture.recorder.events.last { $0.change == .created && $0.origin == "timeline" }?.item
    }

    @Test func aNeverOpenedRecordingExportsThePlanWithoutCaptionsAndWritesNoEdit() async throws {
        let exporter = FakeMediaExporter()
        let fixture = try fixture(exporter: exporter)
        fixture.settings.setValue(.bool(true), forKey: TimelineSettings.Key.gifCaptions)
        let item = try fixture.recording()
        await fixture.sessions.quickGif.perform(item).value
        let job = try #require(exporter.jobs.first)
        #expect(job.edit.zoom.map(\.range) == [MediaRange(start: 5, end: 9)])
        #expect(job.edit.captions.isEmpty)
        #expect(job.format == .gif(width: .w480, fps: 15, burnCaptions: false))
        #expect(job.stem == "Recording 1")
        let gif = try #require(delivered(fixture))
        #expect(gif.kind == .gif)
        #expect(gif.id != item.id)
        #expect(try fixture.metadata.value("dev.msenechal.bugeye.provenance", at: gif.fileURL) == Data("app".utf8))
        #expect(
            try fixture.metadata.value(CaptureFileWriter.identityAttribute, at: gif.fileURL)
                == Data(gif.id.description.utf8))
        #expect(!FileManager.default.fileExists(atPath: fixture.store.editURL(for: item.id).path))
        #expect(fixture.captions.requests.isEmpty)
        #expect(fixture.presenter.panels.first?.title == "Export GIF — Recording 1.mp4")
        #expect(fixture.presenter.panels.first?.summary == "480 × 300 · 15 fps · 01:00")
        #expect(fixture.presenter.panels.first?.panel.closed == 1)
        #expect(fixture.log.lines.contains("quick gif started Recording 1.mp4"))
        #expect(fixture.sessions.lastExport == "Recording 1.gif")
    }

    @Test func aStoredDocumentGivesItsZoomsAndCaptionsWithTheTrimIgnored() async throws {
        let exporter = FakeMediaExporter()
        let fixture = try fixture(exporter: exporter)
        fixture.settings.setValue(.bool(true), forKey: TimelineSettings.Key.gifCaptions)
        fixture.settings.setValue(.int(720), forKey: TimelineSettings.Key.gifWidth)
        fixture.settings.setValue(.int(10), forKey: TimelineSettings.Key.gifFps)
        let item = try fixture.recording()
        var stored = RecordingEdit(
            capture: item.id, duration: 60,
            geometry: VideoGeometry(
                pixelSize: Size2D(width: 2880, height: 1800), pointSize: Size2D(width: 1440, height: 900),
                frameRate: 30))
        stored.trim = MediaRange(start: 10, end: 20)
        stored.zoom = [zoom(30, 35, automatic: false)]
        stored.captions = [cue(1, 3, "Hello")]
        _ = await fixture.store.save(stored)
        let before = try Data(contentsOf: fixture.store.editURL(for: item.id))
        await fixture.sessions.quickGif.perform(item).value
        let job = try #require(exporter.jobs.first)
        #expect(job.edit.trim == MediaRange(start: 0, end: 60))
        #expect(job.edit.zoom.map(\.range.start) == [30])
        #expect(job.edit.captions.map(\.text) == ["Hello"])
        #expect(job.format == .gif(width: .w720, fps: 10, burnCaptions: true))
        #expect(try Data(contentsOf: fixture.store.editURL(for: item.id)) == before)
    }

    @Test func anOpenWindowGivesItsCurrentDocument() async throws {
        let exporter = FakeMediaExporter()
        let fixture = try fixture(exporter: exporter)
        let item = try fixture.recording()
        let session = try #require(await fixture.open(item))
        session.removeAllZooms()
        session.addZoom(at: 40)
        await fixture.sessions.quickGif.perform(item).value
        #expect(exporter.jobs.first?.edit.zoom.map(\.range.start) == [40])
    }

    @Test func theActionIsDisabledWhileRunningAndCancelDeliversNothing() async throws {
        let gate = FakeGate()
        let fixture = try fixture(exporter: FakeMediaExporter(gate: gate))
        let item = try fixture.recording()
        let quick = fixture.sessions.quickGif
        #expect(quick.state(for: item) == .enabled)
        let task = quick.perform(item)
        #expect(quick.state(for: item) == .disabled)
        #expect(await eventually { gate.waiting == 1 })
        fixture.presenter.panels.first?.panel.cancel()
        #expect(quick.state(for: item) == .enabled)
        #expect(fixture.presenter.panels.first?.panel.closed == 1)
        gate.open()
        await task.value
        #expect(delivered(fixture) == nil)
        #expect(fixture.clipboard.written.isEmpty)
    }

    @Test func aFailureShowsTheAppAlert() async throws {
        let fixture = try fixture(exporter: FakeMediaExporter(failure: .notEnoughSpace))
        let item = try fixture.recording()
        await fixture.sessions.quickGif.perform(item).value
        #expect(fixture.presenter.alerts.map(\.title) == ["Couldn't export"])
        #expect(fixture.presenter.alerts.map(\.message) == ["There isn't enough disk space to export it."])
        #expect(fixture.presenter.panels.first?.panel.closed == 1)
        #expect(fixture.sessions.quickGif.state(for: item) == .enabled)
    }

    @Test func anUnreadableRecordingShowsTheOpenAlert() async throws {
        let fixture = try fixture()
        fixture.movieInfo.fail(.noVideoTrack)
        let item = try fixture.recording()
        await fixture.sessions.quickGif.perform(item).value
        #expect(fixture.presenter.alerts.map(\.title) == ["Couldn't open this recording"])
        #expect(fixture.presenter.panels.isEmpty)
    }

    @Test func deletedCancelsIt() async throws {
        let gate = FakeGate()
        let fixture = try fixture(exporter: FakeMediaExporter(gate: gate))
        let item = try fixture.recording()
        let task = fixture.sessions.quickGif.perform(item)
        #expect(await eventually { gate.waiting == 1 })
        fixture.bus.publish(CaptureEvent(change: .deleted, item: item, origin: "quickAccess"))
        #expect(!fixture.sessions.quickGif.isRunning)
        gate.open()
        await task.value
        #expect(delivered(fixture) == nil)
    }

    @Test func quittingWhileItRunsAsksAndStopsIt() async throws {
        let gate = FakeGate()
        let fixture = try fixture(exporter: FakeMediaExporter(gate: gate))
        let item = try fixture.recording()
        _ = fixture.sessions.quickGif.perform(item)
        #expect(await eventually { gate.waiting == 1 })
        #expect(await fixture.sessions.shouldQuit())
        #expect(fixture.presenter.quitAsked == 1)
        #expect(!fixture.sessions.quickGif.isRunning)
        gate.open()
    }
}
