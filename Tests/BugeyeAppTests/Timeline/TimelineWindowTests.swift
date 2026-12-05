import AVFoundation
import AppKit
import BugeyeCore
import BugeyeFeatures
import BugeyeTestSupport
import Foundation
import MacAdapters
import RecordingCore
import Testing

@testable import BugeyeApp

/// Fixed movie facts: a 60 s, 2880 × 1800, 30 fps recording.
struct FixedMovieInfo: MovieInfo {
    func load(_ movie: URL) async throws(MovieLoadError) -> MovieFacts {
        MovieFacts(duration: 60, naturalSize: Size2D(width: 2880, height: 1800), frameRate: 30)
    }
}

@MainActor
final class TimelineAppFixture {
    let dir: TempDirectory
    let bus = CaptureEventBus()
    let metadata = XattrMetadataStore()
    let settings = InMemorySettingsStore()
    let clipboard = FakeClipboard()
    let exporter: FakeMediaExporter
    let motion = FakeMotionEngine()
    var policies: [ActivationPolicy] = []
    var documentWindows: DocumentWindows!
    var sessions: TimelineSessions!
    var windows: TimelineWindows!
    var composersApplied = 0
    /// Hook calls running at once, and the most seen (claude-review on #47: never more than one).
    var hooksInFlight = 0
    var maxHooksInFlight = 0

    init(exporter: FakeMediaExporter = FakeMediaExporter()) throws {
        _ = NSApplication.shared
        self.exporter = exporter
        dir = try TempDirectory("timeline-app")
        documentWindows = DocumentWindows(apply: { [unowned self] in self.policies.append($0) })
        let save = dir.url.appendingPathComponent("Saved", isDirectory: true)
        try FileManager.default.createDirectory(at: save, withIntermediateDirectories: true)
        let delivery = TimelineDelivery(
            ports: TimelineDelivery.Ports(
                fileWriter: CaptureFileWriter(metadata: metadata), bus: bus,
                decorations: ThumbnailDecorations(bus: bus), clipboard: clipboard, notifier: FakeNotifier(),
                settings: settings, home: dir.url.path, saveFolder: { save }))
        sessions = TimelineSessions(
            ports: TimelinePorts(
                motion: motion, captions: FakeCaptionPreparer(), exporter: exporter, movieInfo: FixedMovieInfo(),
                measurer: FakeTextMeasurer(), previewSize: { view, _ in view },
                store: EditStore(home: dir.url.path), bus: bus, documentWindows: documentWindows,
                delivery: delivery, settings: settings, home: dir.url.path, autosaveDelay: .milliseconds(20)))
        let hooks = PreviewHooks(
            makePlayerItem: { [unowned self] source, _ in
                await hookCall()
                return AVPlayerItem(url: source)
            },
            update: { [unowned self] _, _ in await hookCall() })
        windows = TimelineWindows(sessions: sessions, hooks: hooks, log: { _ in })
    }

    private func hookCall() async {
        hooksInFlight += 1
        maxHooksInFlight = max(maxHooksInFlight, hooksInFlight)
        try? await Task.sleep(for: .milliseconds(20))
        hooksInFlight -= 1
        composersApplied += 1
    }

    func recording() throws -> CaptureItem {
        let url = dir.file("Recording 1.mp4")
        try Data("movie".utf8).write(to: url)
        let item = CaptureItem(
            id: CaptureID(), fileURL: url, isSaved: true, kind: .recording, createdAt: Date(), pixelsPerPoint: 2,
            duration: 60)
        try metadata.setValue(Data(item.id.description.utf8), CaptureFileWriter.identityAttribute, at: url)
        try metadata.setValue(Data("{\"app\":\"Keynote\"}".utf8), "dev.msenechal.bugeye.provenance", at: url)
        bus.publish(CaptureEvent(change: .created, item: item, origin: "recording"))
        return item
    }

    func open(_ item: CaptureItem) async throws -> TimelineWindowController {
        await sessions.open(item).value
        return try #require(windows.controller(for: item.id))
    }

    static func key(_ characters: String, code: UInt16, flags: NSEvent.ModifierFlags = []) -> NSEvent {
        NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
            characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
    }

    /// Waits without spinning the run loop.
    static func eventually(_ condition: @MainActor () -> Bool) async -> Bool {
        for _ in 0..<3000 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(1))
        }
        return condition()
    }
}

@MainActor @Suite struct TimelineWindowTests {
    @Test func atTheMinimumSizeNothingIsNegative() async throws {
        let fixture = try TimelineAppFixture()
        let controller = try await fixture.open(try fixture.recording())
        let minimum = TimelineWindowLayout.minimumSize
        #expect(controller.window.contentMinSize == NSSize(width: minimum.width, height: minimum.height))
        controller.window.setContentSize(NSSize(width: minimum.width, height: minimum.height))
        controller.content.layoutSubtreeIfNeeded()
        for view in controller.content.subviews {
            #expect(view.frame.width >= 0 && view.frame.height >= 0)
            #expect(view.frame.minY >= 0)
        }
        #expect(controller.preview.frame.height > 0)
        #expect(controller.lanes.frame.height == CGFloat(TimelineWindowLayout.lanesHeight))
        controller.window.close()
    }

    @Test func theWindowIsTitledByTheFileAndDark() async throws {
        let fixture = try TimelineAppFixture()
        let controller = try await fixture.open(try fixture.recording())
        #expect(controller.window.title == "Recording 1.mp4")
        #expect(controller.window.appearance?.name == .darkAqua)
        #expect(controller.window.styleMask.contains(.resizable))
        #expect(fixture.policies == [.regular])
        controller.window.close()
        #expect(fixture.policies == [.regular, .accessory])
        #expect(fixture.documentWindows.openCount == 0)
    }

    @Test func keysReachTheSession() async throws {
        let fixture = try TimelineAppFixture()
        let controller = try await fixture.open(try fixture.recording())
        let session = controller.session
        typealias F = TimelineAppFixture
        #expect(controller.handleKey(F.key(" ", code: 49)))
        #expect(session.isPlaying)
        #expect(controller.handleKey(F.key(" ", code: 49)))
        #expect(controller.handleKey(F.key("", code: 124, flags: .shift)))
        #expect(session.playhead == 1)
        #expect(controller.handleKey(F.key("", code: 123)))
        #expect(abs(session.playhead - (1 - 1.0 / 30)) < 1e-9)
        session.movePlayhead(to: 10)
        #expect(controller.handleKey(F.key("i", code: 34)))
        session.movePlayhead(to: 40)
        #expect(controller.handleKey(F.key("o", code: 31)))
        #expect(session.document.trim == MediaRange(start: 10, end: 40))
        session.movePlayhead(to: 20)
        #expect(controller.handleKey(F.key("z", code: 6)))
        #expect(session.selectedZoom != nil)
        #expect(controller.handleKey(F.key("", code: 53)))
        #expect(session.selection == nil)
        #expect(controller.handleKey(F.key("c", code: 8)))
        #expect(session.selectedCaption != nil)
        controller.chrome.isEditingCaption = true
        #expect(!controller.handleKey(F.key(" ", code: 49)))
        #expect(!session.isPlaying)
        controller.chrome.isEditingCaption = false
        session.select(.zoom(session.document.zoom[0].id))
        #expect(controller.handleKey(F.key("", code: 51)))
        #expect(session.document.zoom.isEmpty)
        controller.window.close()
    }

    @Test func commandEOpensTheSheet() async throws {
        let fixture = try TimelineAppFixture()
        let controller = try await fixture.open(try fixture.recording())
        let event = TimelineAppFixture.key("e", code: 14, flags: .command)
        #expect(controller.content.performKeyEquivalent(with: event))
        #expect(controller.window.attachedSheet != nil)
        controller.window.close()
    }

    @Test func mainMenuActionsAreAnswered() async throws {
        let fixture = try TimelineAppFixture()
        let controller = try await fixture.open(try fixture.recording())
        let session = controller.session
        for selector in ["undo:", "redo:", "delete:", "zoomIn:", "zoomOut:", "zoomToFit:"] {
            #expect(controller.responds(to: NSSelectorFromString(selector)))
        }
        session.addZoom(at: 10)
        controller.undo(nil)
        #expect(session.document.zoom.isEmpty)
        controller.redo(nil)
        #expect(session.document.zoom.count == 1)
        session.select(.zoom(session.document.zoom[0].id))
        controller.delete(nil)
        #expect(session.document.zoom.isEmpty)
        controller.zoomIn(nil)
        #expect(controller.lanes.layout.zoom == 1.5)
        controller.zoomToFit(nil)
        #expect(controller.lanes.layout.zoom == 1)
        let undo = NSMenuItem(title: "Undo", action: NSSelectorFromString("undo:"), keyEquivalent: "")
        #expect(controller.validateMenuItem(undo))
        controller.window.close()
    }

    @Test func theSheetShowsCaptionChoicesDisabledWithoutCaptions() async throws {
        let fixture = try TimelineAppFixture()
        let controller = try await fixture.open(try fixture.recording())
        let model = controller.session.exportSheet()
        #expect(model.captionsDisabled)
        #expect(model.shownCaptionExport == .off)
        controller.window.close()
    }

    @Test func theYellowFrameDragSetsTheFocus() async throws {
        let fixture = try TimelineAppFixture()
        let controller = try await fixture.open(try fixture.recording())
        let session = controller.session
        controller.window.setContentSize(NSSize(width: 1080, height: 720))
        controller.content.layoutSubtreeIfNeeded()
        session.addZoom(at: 10)
        let frame = try #require(controller.preview.frameRect)
        let start = NSPoint(x: frame.midX, y: frame.midY)
        let before = try #require(session.selectedZoom?.focus)
        func mouse(_ type: NSEvent.EventType, _ point: NSPoint) -> NSEvent {
            let inWindow = controller.preview.convert(point, to: nil)
            return NSEvent.mouseEvent(
                with: type, location: inWindow, modifierFlags: [], timestamp: 0,
                windowNumber: controller.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1,
                pressure: 1)!
        }
        controller.preview.mouseDown(with: mouse(.leftMouseDown, start))
        controller.preview.mouseDragged(with: mouse(.leftMouseDragged, NSPoint(x: start.x + 40, y: start.y)))
        controller.preview.mouseUp(with: mouse(.leftMouseUp, NSPoint(x: start.x + 40, y: start.y)))
        let after = try #require(session.selectedZoom?.focus)
        #expect(after.x > before.x)
        #expect(session.canUndo)
        controller.window.close()
    }

    @Test func theGifPanelShowsProgressAndCancels() async throws {
        var cancelled = 0
        let panel = GifExportPanelController(title: "Export GIF — R.mp4", summary: "480 × 300 · 15 fps · 00:10") {
            cancelled += 1
        }
        #expect(panel.panel.isVisible)
        #expect(panel.panel.styleMask.contains(.nonactivatingPanel))
        #expect(!panel.panel.hidesOnDeactivate)
        panel.setProgress(0.5)
        #expect(panel.state.progress == 0.5)
        panel.close()
        #expect(!panel.panel.isVisible)
        #expect(cancelled == 0)
    }

    /// A full open → edit → export → `created` run with the fakes; the delivered file is a new capture with the
    /// source's preserved attributes on real xattrs (L17).
    @Test func openEditExportDeliversANewCapture() async throws {
        let fixture = try TimelineAppFixture()
        let item = try fixture.recording()
        let controller = try await fixture.open(item)
        let session = controller.session
        session.movePlayhead(to: 5)
        session.setTrimEndAtPlayhead()
        session.export(ExportChoices(format: .mp4, captionExport: .off))
        _ = await TimelineAppFixture.eventually { fixture.sessions.lastExport?.hasSuffix(".mp4") == true }
        #expect(fixture.sessions.lastExport == "Recording 1 (edited).mp4")
        let file = fixture.dir.url.appendingPathComponent("Saved/Recording 1 (edited).mp4")
        #expect(FileManager.default.fileExists(atPath: file.path))
        let identity = try fixture.metadata.value(CaptureFileWriter.identityAttribute, at: file)
        #expect(identity != nil)
        #expect(identity != Data(item.id.description.utf8))
        #expect(
            try fixture.metadata.value("dev.msenechal.bugeye.provenance", at: file)
                == Data("{\"app\":\"Keynote\"}".utf8))
        #expect(fixture.exporter.jobs.first?.edit.trim == MediaRange(start: 0, end: 5))
        controller.window.close()
    }

    /// claude-review on #47: text typed in the caption field is kept when you click a lane before pressing Return.
    @Test func typedCaptionTextIsKeptWhenAnotherBlockIsClicked() async throws {
        let fixture = try TimelineAppFixture()
        let controller = try await fixture.open(try fixture.recording())
        let session = controller.session
        controller.window.setContentSize(NSSize(width: 1080, height: 720))
        controller.content.layoutSubtreeIfNeeded()
        session.addCaption(at: 10)
        let id = try #require(session.selectedCaption?.id)
        controller.chrome.draft = (id, "Typed", "")
        let lanes = controller.lanes
        let zoomLaneY = CGFloat(TimelineWindowLayout.rulerHeight + TimelineWindowLayout.videoLaneHeight) + 10
        let point = lanes.convert(NSPoint(x: lanes.bounds.maxX - 20, y: zoomLaneY), to: nil)
        let click = NSEvent.mouseEvent(
            with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0,
            windowNumber: controller.window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)!
        lanes.mouseDown(with: click)
        #expect(session.document.captions.first { $0.id == id }?.text == "Typed")
        #expect(session.selection == nil)
        controller.window.close()
    }

    /// claude-review on #47: composers applied in a burst never run the preview hooks concurrently.
    @Test func previewHooksRunOneAtATime() async throws {
        let fixture = try TimelineAppFixture()
        let controller = try await fixture.open(try fixture.recording())
        let composer = FakeFrameComposer(outputSize: Size2D(width: 100, height: 60))
        for _ in 0..<5 { controller.preview.apply(composer) }
        try await Task.sleep(for: .milliseconds(10))
        for _ in 0..<5 { controller.preview.apply(composer) }
        _ = await TimelineAppFixture.eventually { fixture.hooksInFlight == 0 && fixture.composersApplied >= 2 }
        try await Task.sleep(for: .milliseconds(100))
        #expect(fixture.maxHooksInFlight == 1)
        controller.window.close()
    }

    /// claude-review on #47: text typed but not committed is kept when the window closes.
    @Test func typedCaptionTextIsKeptWhenTheWindowCloses() async throws {
        let fixture = try TimelineAppFixture()
        let item = try fixture.recording()
        let controller = try await fixture.open(item)
        let session = controller.session
        session.addCaption(at: 10)
        let id = try #require(session.selectedCaption?.id)
        controller.chrome.draft = (id, "Typed", "")
        controller.window.close()
        #expect(session.document.captions.first { $0.id == id }?.text == "Typed")
        await fixture.sessions.finish()
        let stored = await fixture.sessions.ports.store.loadEdit(item.id)
        #expect(stored?.captions.map(\.text) == ["Typed"])
    }

    /// Final review of #47, I1: a closed window's views and session are released.
    @Test func aClosedWindowIsReleased() async throws {
        let fixture = try TimelineAppFixture()
        let item = try fixture.recording()
        weak var weakSession: TimelineSession?
        weak var weakContent: NSView?
        do {
            let controller = try await fixture.open(item)
            weakSession = controller.session
            weakContent = controller.content
            controller.window.close()
        }
        await fixture.sessions.finish()
        _ = await TimelineAppFixture.eventually { weakContent == nil && weakSession == nil }
        #expect(weakContent == nil)
        #expect(weakSession == nil)
    }

    /// Final review of #47, I4: Undo, Redo and Delete reach the session from the first responder.
    @Test func menuActionsGoThroughTheResponderChain() async throws {
        let fixture = try TimelineAppFixture()
        let controller = try await fixture.open(try fixture.recording())
        let session = controller.session
        session.addZoom(at: 10)
        #expect(controller.content.tryToPerform(NSSelectorFromString("undo:"), with: nil))
        #expect(session.document.zoom.isEmpty)
        #expect(controller.content.tryToPerform(NSSelectorFromString("redo:"), with: nil))
        #expect(session.document.zoom.count == 1)
        session.select(.zoom(session.document.zoom[0].id))
        #expect(controller.content.tryToPerform(NSSelectorFromString("delete:"), with: nil))
        #expect(session.document.zoom.isEmpty)
        #expect(controller.content.tryToPerform(NSSelectorFromString("zoomIn:"), with: nil))
        #expect(controller.lanes.layout.zoom == 1.5)
        controller.window.close()
    }

    /// Final review of #47, I2: the export takes the caption field's typed text.
    @Test func exportTakesTheTypedCaptionText() async throws {
        let fixture = try TimelineAppFixture()
        let controller = try await fixture.open(try fixture.recording())
        let session = controller.session
        session.addCaption(at: 10)
        let id = try #require(session.selectedCaption?.id)
        controller.chrome.draft = (id, "Typed", "")
        controller.showExportSheet()
        #expect(session.document.captions.first { $0.id == id }?.text == "Typed")
        #expect(controller.sheetState?.model.captionsDisabled == false)
        controller.window.close()
    }

    /// Final review of #47, I7: the sheet shows progress, closes when delivered, and closes with the alert on failure.
    @Test func theSheetShowsProgressAndClosesWhenDone() async throws {
        let gate = FakeGate()
        let fixture = try TimelineAppFixture(exporter: FakeMediaExporter(gate: gate))
        let controller = try await fixture.open(try fixture.recording())
        let event = TimelineAppFixture.key("e", code: 14, flags: .command)
        #expect(controller.content.performKeyEquivalent(with: event))
        let state = try #require(controller.sheetState)
        state.onExport?(state.choices)
        #expect(controller.sheetState?.progress != nil)
        gate.open()
        #expect(await TimelineAppFixture.eventually { controller.sheetState == nil })
        #expect(fixture.sessions.lastExport?.hasSuffix(".mp4") == true)
        controller.window.close()
    }

    @Test func aFailedExportClosesTheSheetAndShowsTheAlert() async throws {
        let fixture = try TimelineAppFixture(exporter: FakeMediaExporter(failure: .encoderFailed))
        let controller = try await fixture.open(try fixture.recording())
        controller.showExportSheet()
        let state = try #require(controller.sheetState)
        state.onExport?(state.choices)
        #expect(await TimelineAppFixture.eventually { controller.sheetState == nil && !controller.session.isExporting })
        #expect(fixture.sessions.lastExport == "error: The video couldn't be encoded.")
        controller.close()
    }

    /// Final review of #47, I7: the panel's Cancel runs the cancel action and hides it.
    @Test func theGifPanelsCancelCancels() {
        var cancelled = 0
        let panel = GifExportPanelController(title: "Export GIF — R.mp4", summary: "") { cancelled += 1 }
        panel.cancelled()
        #expect(cancelled == 1)
        #expect(!panel.panel.isVisible)
    }

    /// Final review of #47, I3: the yellow frame is a layer above the video.
    @Test func theYellowFrameIsAboveTheVideo() async throws {
        let fixture = try TimelineAppFixture()
        let controller = try await fixture.open(try fixture.recording())
        controller.window.setContentSize(NSSize(width: 1080, height: 720))
        controller.content.layoutSubtreeIfNeeded()
        controller.session.addZoom(at: 10)
        let sublayers = try #require(controller.preview.layer?.sublayers)
        #expect(sublayers.last === controller.preview.frameLayer)
        #expect(!controller.preview.frameLayer.isHidden)
        controller.session.select(nil)
        #expect(controller.preview.frameLayer.isHidden)
        controller.window.close()
    }
}
