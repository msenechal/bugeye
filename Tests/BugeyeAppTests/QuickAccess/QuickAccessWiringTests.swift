import BugeyeCore
import BugeyeFeatures
import BugeyeTestSupport
import Foundation
import QuickAccessCore
import Testing

@testable import BugeyeApp

/// The wiring with a fake system and no animation, so no test leaves a panel on screen (final review of #19, I1).
@MainActor @Suite struct QuickAccessWiringTests {
    let log = SystemLog()

    func context(_ home: TempDirectory) -> AppContext {
        AppContext.testing(home: home.url.path, modules: [GeneralModule()] + QuickAccessWiring.modules)
    }

    func install(_ context: AppContext) -> QuickAccessController {
        QuickAccessWiring.install(
            context, system: log.system(anchor: Rect2D(x: 0, y: 25, width: 1512, height: 920)), animated: false)
    }

    func item(_ home: TempDirectory) -> CaptureItem {
        CaptureItem(
            id: CaptureID(), fileURL: home.file("Screenshot.png"), isSaved: false, kind: .screenshot, createdAt: Date(),
            pixelsPerPoint: 2)
    }

    @Test func theModuleIsQuickAccess() {
        #expect(QuickAccessWiring.modules.map(\.id) == ["quickAccess"])
    }

    @Test func installRegistersHandlersPaneAndDebugCommand() throws {
        let home = try TempDirectory("qa-wiring")
        defer { home.remove() }
        let context = context(home)
        let controller = install(context)
        #expect(controller.hosts.isEmpty)  // no panel until a `created` (contracts §4.5)
        #expect(context.router.quickAccessHandler(for: QuickAccessActionID.reveal) != nil)
        #expect(context.router.quickAccessHandler(for: QuickAccessActionID.delete) != nil)
        #expect(context.router.duplicates.isEmpty)
        #expect(context.settingsPanes.hasView(for: "quickAccess"))
        #expect(context.settingsPanes.duplicates.isEmpty)
        #if DEBUG
            #expect(context.debugCommands.handler(for: "quickAccess.stack")?("") == "[]")
            #expect(context.debugCommands.duplicates.isEmpty)
        #endif
    }

    /// Shown in Settings: after General and before AI (final review of #19, M11).
    @Test func thePaneIsShownInSettings() throws {
        let home = try TempDirectory("qa-wiring")
        defer { home.remove() }
        let context = context(home)
        _ = install(context)
        let panes = SettingsView.visiblePanes(
            SettingsLayout.panes(for: context.registry), settingsPanes: context.settingsPanes
        ).map(\.id)
        #expect(panes.first == "general")
        #expect(panes.contains("quickAccess"))
        #expect(panes.firstIndex(of: "quickAccess")! < panes.firstIndex(of: SettingsLayout.aiPane.id)!)
    }

    @Test func aCreatedEventShowsAThumbnailAndADeletedOneClosesIt() throws {
        let home = try TempDirectory("qa-wiring")
        defer { home.remove() }
        let context = context(home)
        let controller = install(context)
        let item = item(home)
        context.captureEvents.publish(CaptureEvent(change: .created, item: item, origin: "capture"))
        #expect(controller.hosts.count == 1)
        #if DEBUG
            let stack = try #require(context.debugCommands.handler(for: "quickAccess.stack")?(""))
            #expect(stack.contains("\"file\":\"Screenshot.png\""))
        #endif
        context.captureEvents.publish(CaptureEvent(change: .deleted, item: item, origin: "capture"))
        #expect(controller.hosts.isEmpty)
    }

    @Test func theRegisteredRevealHandlerRunsTheBuiltIn() throws {
        let home = try TempDirectory("qa-wiring")
        defer { home.remove() }
        let context = context(home)
        let controller = install(context)
        let item = item(home)
        context.captureEvents.publish(CaptureEvent(change: .created, item: item, origin: "capture"))
        let reveal = try #require(context.router.quickAccessHandler(for: QuickAccessActionID.reveal))
        reveal.perform(QuickAccessActionContext(actionID: QuickAccessActionID.reveal, items: [item], trigger: .menu))
        #expect(log.calls == ["reveal Screenshot.png"])
        controller.handle(.closeTapped(item.id))
    }

    @Test func theRegisteredDeleteHandlerRunsTheBuiltIn() async throws {
        let home = try TempDirectory("qa-wiring")
        defer { home.remove() }
        let context = context(home)
        let controller = install(context)
        let item = item(home)  // no file on disk: Delete of a file already gone counts as done (Q11)
        context.captureEvents.publish(CaptureEvent(change: .created, item: item, origin: "capture"))
        let recorder = CaptureEventRecorder(context.captureEvents)
        let delete = try #require(context.router.quickAccessHandler(for: QuickAccessActionID.delete))
        delete.perform(QuickAccessActionContext(actionID: QuickAccessActionID.delete, items: [item], trigger: .menu))
        // The file work runs off the main actor; its result comes back through an await, not the run loop.
        for _ in 0..<200 where !controller.hosts.isEmpty { try await Task.sleep(for: .milliseconds(10)) }
        #expect(controller.hosts.isEmpty)
        #expect(recorder.changes == [.deleted])
    }
}
