import AppKit
import BugeyeCore
import BugeyeFeatures
import BugeyeTestSupport
import Foundation
import RecordingCore
import Testing

@testable import BugeyeApp

@MainActor @Suite struct TimelineWiringTests {
    @Test func registersBothQuickAccessActionsAndTheOpenerAndShowsNothing() throws {
        _ = NSApplication.shared
        let home = try TempDirectory("timeline-wiring")
        let context = AppContext.testing(home: home.url.path, modules: [GeneralModule()] + TimelineWiring.modules)
        let windowsBefore = NSApp.windows.filter(\.isVisible).count
        TimelineWiring.install(context, captions: FakeCaptionPreparer())
        #expect(context.router.quickAccessHandler(for: "timeline.edit") != nil)
        #expect(context.router.quickAccessHandler(for: "timeline.exportGif") != nil)
        #expect(context.router.canOpen(.recording))
        #expect(context.router.duplicates.isEmpty)
        #expect(NSApp.windows.filter(\.isVisible).count == windowsBefore)
        let specs = TimelineWiring.modules.flatMap { $0.quickAccessActions() }
        #expect(specs.first { $0.id == "timeline.edit" }?.placement == .primary)
        let gif = try #require(specs.first { $0.id == "timeline.exportGif" })
        #expect(gif.placement == .menu && gif.order == 850 && gif.kinds == [.recording])
        let item = CaptureItem(
            id: CaptureID(), fileURL: home.url.appendingPathComponent("R.mp4"), isSaved: true, kind: .recording,
            createdAt: Date(), pixelsPerPoint: 2)
        #expect(context.router.quickAccessHandler(for: "timeline.exportGif")?.state(item) == .enabled)
    }
}
