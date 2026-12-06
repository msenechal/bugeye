import AppKit
import BugeyeCore
import BugeyeFeatures
import BugeyeTestSupport
import Foundation
import RecordingCore
import Testing

@testable import BugeyeApp

@MainActor @Suite(.serialized) struct TimelineWiringTests {
    @Test func registersBothQuickAccessActionsAndTheOpenerAndShowsNothing() throws {
        _ = NSApplication.shared
        let home = try TempDirectory("timeline-wiring")
        defer { home.remove() }
        let context = AppContext.testing(home: home.url.path, modules: [GeneralModule()] + TimelineWiring.modules)
        let windowsBefore = NSApp.windows.filter(\.isVisible).count
        TimelineWiring.install(context, captions: FakeCaptionPreparer())
        #expect(context.router.quickAccessHandler(for: "timeline.edit") != nil)
        #expect(context.router.quickAccessHandler(for: "timeline.exportGif") != nil)
        #expect(context.router.canOpen(.recording))
        #expect(context.router.duplicates.isEmpty)
        #expect(NSApp.windows.filter(\.isVisible).count == windowsBefore)
        #expect(context.documentWindows.openCount == 0)
        let specs = TimelineWiring.modules.flatMap { $0.quickAccessActions() }
        #expect(specs.first { $0.id == "timeline.edit" }?.placement == .primary)
        let gif = try #require(specs.first { $0.id == "timeline.exportGif" })
        #expect(gif.placement == .menu && gif.order == 850 && gif.kinds == [.recording])
        let item = CaptureItem(
            id: CaptureID(), fileURL: home.url.appendingPathComponent("R.mp4"), isSaved: true, kind: .recording,
            createdAt: Date(), pixelsPerPoint: 2)
        #expect(context.router.quickAccessHandler(for: "timeline.exportGif")?.state(item) == .enabled)
    }

    /// Final review of #53, I4: the installed wiring opens a real window (so the window side is retained), a second
    /// open brings it forward, and quitting closes it once with `editingEnded`.
    @Test(.enabled(EncoderProbe.noH264) { await EncoderProbe.shouldRun(.h264) })
    func theOpenerAndEditOpenOneWindowAndQuitClosesIt() async throws {
        _ = NSApplication.shared
        let home = try TempDirectory("timeline-wiring-open")
        defer { home.remove() }
        let context = AppContext.testing(home: home.url.path, modules: [GeneralModule()] + TimelineWiring.modules)
        TimelineWiring.install(context, captions: FakeCaptionPreparer())
        let recorder = CaptureEventRecorder(context.captureEvents)
        let movie = home.url.appendingPathComponent("Recording 1.mp4")
        try await SyntheticMovie.write(to: movie, width: 160, height: 100, duration: 1, fps: 30, codec: .h264)
        let item = CaptureItem(
            id: CaptureID(), fileURL: movie, isSaved: true, kind: .recording, createdAt: Date(), pixelsPerPoint: 2,
            duration: 1)
        context.captureEvents.publish(CaptureEvent(change: .created, item: item, origin: "recording"))

        #expect(context.router.open(item))
        #expect(await Self.eventually { context.documentWindows.openCount == 1 })
        context.router.quickAccessHandler(for: "timeline.edit")?.perform(
            QuickAccessActionContext(actionID: "timeline.edit", items: [item], trigger: .strip))
        try await Task.sleep(for: .milliseconds(200))
        #expect(context.documentWindows.openCount == 1)
        #expect(recorder.changes.filter { $0 == .editingStarted }.count == 1)

        #expect(await context.termination.shouldTerminate())
        #expect(context.documentWindows.openCount == 0)
        #expect(recorder.changes.filter { $0 == .editingEnded }.count == 1)
    }

    static func eventually(_ condition: @MainActor () -> Bool) async -> Bool {
        for _ in 0..<5000 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(1))
        }
        return condition()
    }
}
