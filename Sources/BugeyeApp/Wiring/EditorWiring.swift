import AppKit
import BugeyeCore
import BugeyeFeatures
import EditorCore

/// The editor's registration (E2, K7): the module, the Quick Access Edit action (button and double-click),
/// Open Last Capture, the screenshot opener and the quit prompt.
@MainActor
enum EditorWiring {
    static let modules: [any FeatureModule] = [EditorModule()]

    /// `prompts` and `activate` are the manager's (tests pass scripted prompts and a recorder). Returns the
    /// manager, which `context` retains.
    @discardableResult
    static func install(
        _ context: AppContext, prompts: any EditorPrompts = SheetPrompts(),
        activate: @escaping @MainActor () -> Void = { NSApp.activate() }
    ) -> EditorManager {
        let manager = EditorManager(
            environment: EditorManager.environment(
                bus: context.captureEvents, documentWindows: context.documentWindows, writer: context.fileWriter,
                clipboard: context.clipboard, notifier: context.notifier,
                saveFolder: { [general = context.general] in general.folderURL }
            ), prompts: prompts, activate: activate)
        let lastCapture = LastCapture(bus: context.captureEvents, router: context.router)
        context.retain(manager)
        context.retain(lastCapture)

        context.router.onQuickAccessAction(
            EditorModule.editActionID,
            QuickAccessActionHandler(perform: { [weak manager] action in
                guard let item = action.items.first, item.kind == .screenshot else { return }
                manager?.open(item)
            }))
        context.router.onMenuItem(
            EditorModule.openLastCaptureID, isEnabled: { [weak lastCapture] in lastCapture?.isEnabled ?? false },
            perform: { [weak lastCapture] in lastCapture?.open() })
        context.router.onOpen(.screenshot) { [weak manager] item in manager?.open(item) }
        context.termination.addAsk { [weak manager] in await manager?.sessions.shouldTerminate() ?? true }
        return manager
    }
}
