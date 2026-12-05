import AICore
import BugeyeCore
import BugeyeFeatures
import MacAdapters
import MotionCore
import SwiftUI
import os

/// The captions epic's wiring (Wave 2 contracts §4.7, captions §6): the Captions pane, the debug commands, and the
/// caption pipeline the timeline uses. One `AppleSpeechTranscriber` is shared by the pipeline and the pane (S20).
@MainActor
enum CaptionsWiring {
    static let modules: [any FeatureModule] = [CaptionsModule()]

    struct Adapters {
        var speech: any SpeechTranscribing
        var onDevice: any CaptionCleaning
        var screen: any ScreenTextSource
        var motion: any MotionEngine
    }

    /// Returns the caption pipeline the timeline uses.
    static func install(_ context: AppContext) -> any CaptionPreparing {
        install(
            context,
            adapters: Adapters(
                speech: AppleSpeechTranscriber(),
                onDevice: OnDeviceCaptionCleaner(
                    instructions: CleanupPrompt.system, message: CleanupPrompt.message(for:)),
                screen: MovieScreenText(), motion: Motion()))
    }

    /// Tests pass fakes.
    static func install(_ context: AppContext, adapters: Adapters) -> any CaptionPreparing {
        let general = context.general
        let claude = ClaudeCaptionCleaner(
            client: context.llm, model: { await MainActor.run { general.settings.aiModel } })
        let pipeline = CaptionPipeline(
            speech: adapters.speech, onDevice: adapters.onDevice, claude: claude, screen: adapters.screen,
            motion: adapters.motion, settings: context.settingsStore, log: { CaptionsWiring.log($0) })
        let store = context.settingsStore
        context.settingsPanes.register(CaptionsModule().id) {
            AnyView(
                CaptionsPane(
                    model: CaptionsPaneModel(store: store, speech: adapters.speech, onDevice: adapters.onDevice)))
        }
        #if DEBUG
            DebugCaptions.register(
                context,
                debug: DebugCaptions(
                    pipeline: pipeline, store: store, speech: adapters.speech, onDevice: adapters.onDevice))
        #endif
        return pipeline
    }

    nonisolated private static let logger = Logger(subsystem: CaptureFolders.bundleID, category: "captions")

    /// The pipeline's lines hold case names and counts only, never words, terms or text (S18), so they are public.
    nonisolated static func log(_ line: String) {
        logger.notice("\(line, privacy: .public)")
    }
}
