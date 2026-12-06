import BugeyeCore
import BugeyeFeatures
import Foundation
import MacAdapters
import MotionCore
import RecordingCore
import os

/// The timeline epic's wiring (spec §6): the window, Quick Access `Edit` and ⋯ → `Export GIF…` (N33), the opener for
/// recordings, the termination participants, the debug commands; `Motion()`, the caption pipeline and
/// `MediaExporter()` installed behind their seams. Nothing is shown at install.
@MainActor
enum TimelineWiring {
    static let modules: [any FeatureModule] = [TimelineModule()]

    static func install(_ context: AppContext, captions: any CaptionPreparing) {
        let logger = Logger(subsystem: CaptureFolders.bundleID, category: "timeline")
        let log: @Sendable (String) -> Void = { line in logger.notice("\(line, privacy: .public)") }
        let store = EditStore(home: context.home, log: log)
        let delivery = TimelineDelivery(
            ports: TimelineDelivery.Ports(
                fileWriter: context.fileWriter, bus: context.captureEvents,
                decorations: context.thumbnailDecorations, clipboard: context.clipboard, notifier: context.notifier,
                settings: context.settingsStore, home: context.home,
                saveFolder: { [general = context.general] in general.folderURL }, log: { log($0) }))
        let sessions = TimelineSessions(
            ports: TimelinePorts(
                motion: Motion(), captions: captions, exporter: MediaExporter(), movieInfo: AssetMovieInfo(),
                measurer: CoreTextMeasurer(),
                previewSize: { ExportBudget.previewSize(viewPixels: $0, source: $1) }, store: store,
                bus: context.captureEvents, documentWindows: context.documentWindows, delivery: delivery,
                settings: context.settingsStore, home: context.home, log: log))
        let windows = TimelineWindows(
            sessions: sessions,
            hooks: PreviewHooks(
                makePlayerItem: { source, composer in
                    try await PreviewComposition.playerItem(source: source, composer: composer)
                },
                update: { item, composer in try await PreviewComposition.update(item, composer: composer) }),
            log: { log($0) })

        context.router.onQuickAccessAction(
            TimelineModule.editActionID,
            QuickAccessActionHandler(
                state: { $0.kind == .recording ? .enabled : .hidden },
                perform: { [weak sessions] action in
                    guard let item = action.items.first else { return }
                    sessions?.open(item)
                }))
        context.router.onQuickAccessAction(
            TimelineModule.exportGifActionID,
            QuickAccessActionHandler(
                state: { [weak sessions] item in sessions?.quickGif.state(for: item) ?? .hidden },
                perform: { [weak sessions] action in
                    guard let item = action.items.first else { return }
                    sessions?.quickGif.perform(item)
                }))
        context.router.onOpen(.recording) { [weak sessions] item in sessions?.open(item) }
        context.termination.addAsk { [weak sessions] in await sessions?.shouldQuit() ?? true }
        context.termination.addFinish { [weak sessions] in await sessions?.finish() }
        #if DEBUG
            DebugTimelineCommands.register(context.debugCommands, sessions: sessions)
        #endif
        // At launch, not at install, so building the services (as AppServicesTests do) touches no files (L26).
        context.onLaunch { [weak sessions] in Task { await sessions?.removeStaleExportFolders() } }
        context.retain(sessions)
        context.retain(windows)
    }
}
