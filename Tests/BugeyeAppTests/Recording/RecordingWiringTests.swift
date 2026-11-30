import AppKit
import BugeyeCore
import BugeyeFeatures
import BugeyeTestSupport
import CaptureCore
import Foundation
import RecordingCore
import Testing

@testable import BugeyeApp

@MainActor @Suite struct RecordingWiringTests {
    private func dependencies(_ surfaces: FakeSurfaces) -> RecordingController.Dependencies {
        RecordingController.Dependencies(
            makeRecorder: { _ in FakeRecorder() }, surfaces: surfaces, overlays: nil,
            permissions: FakeMediaPermissions(), reader: nil, devices: { ([], []) },
            freeBytes: { _ in 50_000_000_000 }, hostNow: { 1000 }, convert: { _, mp4, _, _ in .converted(mp4) },
            firstFrame: { _ in nil }, display: { _ in (CGRect(x: 0, y: 0, width: 1512, height: 982), 2) },
            primaryHeight: { 982 })
    }

    @Test func theModuleIsRecording() {
        #expect(RecordingWiring.modules.map(\.id) == ["recording"])
    }

    @Test func installRegistersTheMenuHotkeyOverrideEntriesPaneAndDebugCommand() throws {
        let home = try TempDirectory("home")
        defer { home.remove() }
        let context = AppContext.testing(home: home.url.path, modules: [GeneralModule(), RecordingModule()])
        RecordingWiring.install(context, dependencies: dependencies(FakeSurfaces()))
        #expect(context.router.duplicates.isEmpty)
        #expect(context.router.isMenuItemEnabled("recording.record"))
        for id in ["recording.pause", "recording.resume", "recording.stop", "recording.restart", "recording.discard"] {
            #expect(context.router.isMenuItemEnabled(id))
        }
        #expect(context.settingsPanes.hasView(for: "recording"))
        #expect(context.settingsPanes.duplicates.isEmpty)
        #if DEBUG
            #expect(context.debugCommands.handler(for: "recording.state")?("") == "idle")
        #endif
        // The hotkey starts a selection.
        let selector = FakeAreaSelector(results: [])
        context.areaSelector.target = selector
        #expect(context.router.performHotkey("recording.toggle"))
        #expect(context.screenActivity.active == [.recordingSetup])
    }

    @Test func aCrashedTakeIsRecoveredAtLaunchWithItsNotice() async throws {
        let home = try TempDirectory("home")
        defer { home.remove() }
        let notifier = FakeNotifier()
        let settings = InMemorySettingsStore([OutputSettings.Key.copyToClipboard: .bool(false)])
        let context = AppContext.testing(
            home: home.url.path, settings: settings, notifier: notifier, modules: [GeneralModule(), RecordingModule()])
        let events = CaptureEventRecorder(context.captureEvents)
        let folder = CaptureFolders.recordingsInProgress(home: home.url.path)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let movie = folder.appendingPathComponent(TakeRecovery.movieName(take: UUID()))
        try Data(repeating: 7, count: 100_000).write(to: movie)
        let old = Date(timeIntervalSinceNow: -3600)
        try FileManager.default.setAttributes([.modificationDate: old, .creationDate: old], ofItemAtPath: movie.path)
        let controller = RecordingController(context: context, dependencies: dependencies(FakeSurfaces()))
        await controller.recoverTakes()
        #expect(events.events.map(\.change) == [.created])
        #expect(events.events.first?.item.fileURL.pathExtension == "mov")
        #expect(
            notifier.posts.contains(
                FakeNotifier.Post(
                    title: "Recovered a recording",
                    body: "Bugeye quit while recording. What was recorded has been kept.")))
        #expect(!FileManager.default.fileExists(atPath: movie.path))
    }

    /// Capture's real controller as the selector, installed beside Recording (the seam this PR wires, K15 and
    /// contracts §6 item 3; final review I2).
    @MainActor struct WithCapture {
        let home: TempDirectory
        let context: AppContext
        let capture: CaptureWiring.Installed
        let notifications = NotificationCenter()

        init(surfaces: FakeSurfaces) throws {
            home = try TempDirectory("home")
            context = AppContext.testing(
                home: home.url.path, modules: [GeneralModule()] + CaptureWiring.modules + RecordingWiring.modules)
            let off = Dictionary(
                uniqueKeysWithValues: [28, 29, 30, 31, 184, 181].map {
                    ($0, SymbolicHotkey(enabled: false, parameters: []))
                })
            capture = CaptureWiring.install(
                context,
                adapters: CaptureWiring.Adapters(
                    screenSource: FakeScreenSource(displays: [
                        DisplayInfo(id: DisplayID(1), frame: Rect2D(x: 0, y: 0, width: 400, height: 300), scale: 2)
                    ]),
                    windowList: FakeWindowListReader(), pipeline: FakeImagePipeline(),
                    registrar: FakeHotkeyRegistrar(), systemShortcuts: FakeSystemShortcutReader(hotkeys: off),
                    notifications: notifications))
        }
    }

    private func settle(_ condition: @MainActor () -> Bool) async {
        for _ in 0..<1000 where !condition() { try? await Task.sleep(for: .milliseconds(5)) }
    }

    @Test func theRecordingHotkeyOpensCapturesSelectorWithTheRecordingHintAndEscEndsSetUp() async throws {
        let s = try WithCapture(surfaces: FakeSurfaces())
        defer { s.home.remove() }
        RecordingWiring.install(s.context, dependencies: dependencies(FakeSurfaces()))
        #expect(s.context.router.duplicates.isEmpty)
        #expect(s.context.settingsPanes.duplicates.isEmpty)
        #expect(s.context.areaSelector.target === s.capture.controller)

        #expect(s.context.router.performHotkey("recording.toggle"))
        await s.capture.controller.waitUntil(.selecting)
        #expect(s.capture.controller.overlay(for: DisplayID(1))?.hint == RecordingStrings.selectionHint)
        #expect(s.context.screenActivity.active == [.recordingSetup])
        // A screenshot is refused while Recording is setting up.
        #expect(!s.context.screenActivity.allows(.screenshot))

        s.capture.controller.send(.globalEscape)
        await settle { s.context.screenActivity.active.isEmpty }
        #expect(s.context.screenActivity.active.isEmpty)
        #expect(s.capture.controller.phase == .idle)
        s.capture.launch.stop()
    }

    @Test func aRecordingCantStartDuringAScreenshotSelection() async throws {
        let s = try WithCapture(surfaces: FakeSurfaces())
        defer { s.home.remove() }
        RecordingWiring.install(s.context, dependencies: dependencies(FakeSurfaces()))
        s.capture.controller.request(.area)
        await s.capture.controller.waitUntil(.selecting)
        #expect(s.context.screenActivity.active == [.screenshotSelection])
        s.context.router.performHotkey("recording.toggle")
        #expect(!s.context.screenActivity.active.contains(.recordingSetup))
        s.capture.controller.send(.globalEscape)
        await settle { s.context.screenActivity.active.isEmpty }
        #expect(s.context.screenActivity.active.isEmpty)
        s.capture.launch.stop()
    }

    /// The timeline store's subscription: deleting a recording deletes its timeline.
    @Test func deletingARecordingDeletesItsTimeline() async throws {
        let home = try TempDirectory("home")
        defer { home.remove() }
        let context = AppContext.testing(home: home.url.path, modules: [GeneralModule(), RecordingModule()])
        RecordingWiring.install(context, dependencies: dependencies(FakeSurfaces()))
        let id = CaptureID()
        let timeline = EventTimeline.url(for: id, home: home.url.path)
        try FileManager.default.createDirectory(
            at: timeline.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("{}\n".utf8).write(to: timeline)
        let item = CaptureItem(
            id: id, fileURL: home.url.appendingPathComponent("r.mov"), isSaved: true, kind: .recording,
            createdAt: Date(), pixelsPerPoint: 2, duration: 3)
        context.captureEvents.publish(CaptureEvent(change: .deleted, item: item, preview: nil, origin: "test"))
        await settle { !FileManager.default.fileExists(atPath: timeline.path) }
        #expect(!FileManager.default.fileExists(atPath: timeline.path))
    }
}
