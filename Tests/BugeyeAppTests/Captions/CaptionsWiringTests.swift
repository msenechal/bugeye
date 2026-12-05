import AICore
import AppKit
import BugeyeCore
import BugeyeFeatures
import BugeyeTestSupport
import Foundation
import SwiftUI
import Testing

@testable import BugeyeApp

@MainActor @Suite struct CaptionsWiringTests {
    func adapters(
        speech: FakeSpeechTranscriber = FakeSpeechTranscriber(result: .success(SpeechTranscript(words: []))),
        onDevice: FakeCaptionCleaner = FakeCaptionCleaner()
    ) -> CaptionsWiring.Adapters {
        CaptionsWiring.Adapters(
            speech: speech, onDevice: onDevice, screen: FakeScreenText(), motion: FakeMotionEngine())
    }

    @Test func theModuleIsCaptions() {
        #expect(CaptionsWiring.modules.map(\.id) == ["captions"])
    }

    @Test func installRegistersThePaneAndCommandsAndReturnsAPipeline() async throws {
        let home = try TempDirectory("home")
        defer { home.remove() }
        let context = AppContext.testing(home: home.url.path, modules: [GeneralModule(), CaptionsModule()])
        let pipeline = CaptionsWiring.install(context, adapters: adapters())
        #expect(pipeline is CaptionPipeline)
        #expect(context.settingsPanes.hasView(for: "captions"))
        #expect(context.settingsPanes.duplicates.isEmpty)
        let request = CaptionRequest(
            movie: URL(fileURLWithPath: "/tmp/none.mov"), capture: CaptureID(), duration: 5, timeline: nil)
        let result = await pipeline.prepare(request) { _ in }
        #expect(result.notice == .noSpeech)
        #if DEBUG
            #expect(context.debugCommands.handler(for: "captions.result")?("") == "none")
            #expect(
                context.debugCommands.handler(for: "captions.state")?("")?.hasPrefix("{\"cleanup\":\"onDevice\"")
                    == true)
            #expect(context.debugCommands.duplicates.isEmpty)
        #endif
    }

    @Test func theRealInstallBuildsWithTheLiveAdapters() throws {
        let home = try TempDirectory("home")
        defer { home.remove() }
        let context = AppContext.testing(home: home.url.path, modules: [GeneralModule(), CaptionsModule()])
        #expect(CaptionsWiring.install(context) is CaptionPipeline)
    }

    @Test func claudeRequestsUseTheModelSetting() async throws {
        let home = try TempDirectory("home")
        defer { home.remove() }
        let settings = InMemorySettingsStore([
            "captions.cleanup": .string("claude"), "captions.claudeAgreed": .bool(true),
            AppSettings.Key.aiModel: .string("claude-sonnet-5-5"),
        ])
        let llm = FakeLLM()
        let context = AppContext.testing(
            home: home.url.path, settings: settings, llm: llm, modules: [GeneralModule(), CaptionsModule()])
        let words = SpeechTranscript(words: [SpokenWord(text: "hello", range: MediaRange(start: 0, end: 0.5))])
        let pipeline = CaptionsWiring.install(
            context, adapters: adapters(speech: FakeSpeechTranscriber(result: .success(words))))
        _ = await pipeline.prepare(
            CaptionRequest(
                movie: URL(fileURLWithPath: "/tmp/none.mov"), capture: CaptureID(), duration: 1, timeline: nil)
        ) { _ in }
        #expect(llm.requests.first?.model == "claude-sonnet-5-5")
    }
}

@MainActor @Suite struct CaptionsPaneTests {
    func render(_ pane: CaptionsPane) -> NSSize {
        let host = NSHostingView(rootView: pane.frame(width: 600))
        host.layoutSubtreeIfNeeded()
        return host.fittingSize
    }

    @Test(arguments: [SpeechAvailability.ready, .needsDownload, .unsupported])
    func rendersEachSpeechStatusSmoke(_ availability: SpeechAvailability) async {
        let model = CaptionsPaneModel(
            store: InMemorySettingsStore(), speech: FakeSpeechTranscriber(availability: availability),
            onDevice: FakeCaptionCleaner(availability: .unavailable(.appleIntelligenceOff)))
        await model.refresh()
        // A smoke render (a Form always has height); the text it shows is the model's, asserted here.
        #expect(render(CaptionsPane(model: model)).height > 0)
        let expected: SpeechModelStatus =
            switch availability {
            case .ready: .installed
            case .needsDownload: .needsDownload
            case .unsupported: .unsupported
            }
        #expect(model.speech == expected)
        #expect(model.speech?.offersDownload == (availability == .needsDownload))
        #expect(model.appleIntelligenceLine == AppleIntelligenceStatus.off.message(for: .onDevice))
    }

    @Test func theConsentBindingAndTheModelsAnswers() {
        let store = InMemorySettingsStore()
        let model = CaptionsPaneModel(store: store, speech: FakeSpeechTranscriber(), onDevice: FakeCaptionCleaner())
        let pane = CaptionsPane(model: model, activate: {})
        _ = render(pane)
        model.choose(.claude)
        let binding = CaptionsPane.consentBinding(model)
        #expect(binding.wrappedValue)
        binding.wrappedValue = false  // dismissed: Cancel
        #expect(model.engine == .onDevice && store.value(forKey: "captions.claudeAgreed") == nil)
        model.choose(.claude)
        model.confirmClaude()  // Use Claude
        #expect(!binding.wrappedValue && model.engine == .claude)
        #expect(store.value(forKey: "captions.claudeAgreed") == .bool(true))
    }

    #if DEBUG
        /// Final review of #51, I1: recording names and Application Support hold spaces.
        @Test func preparePathsMayHoldSpaces() {
            let movie = "/Users/m/Pictures/Bugeye/Recording 2026-12-05 at 14.03.12.mp4"
            let timeline = "/Users/m/Library/Application Support/dev.msenechal.bugeye/Timelines/x.timeline.jsonl"
            #expect(DebugCaptions.paths(movie)! == (movie, nil))
            #expect(DebugCaptions.paths("\(movie) \(timeline)")! == (movie, timeline))
            #expect(DebugCaptions.paths("relative.mov") == nil)
        }

        @Test func prepareRefusesAMissingMovieOrTimeline() throws {
            let home = try TempDirectory("home")
            defer { home.remove() }
            let movie = home.file("a b.mov")
            try Data("x".utf8).write(to: movie)
            let debug = DebugCaptions(
                pipeline: UnavailableCaptions(), store: InMemorySettingsStore(), speech: FakeSpeechTranscriber(),
                onDevice: FakeCaptionCleaner())
            #expect(debug.prepare("/nowhere/x.mov") == "error: movie path")
            #expect(debug.prepare("\(movie.path) /nowhere/t.timeline.jsonl") == "error: timeline")
            #expect(debug.prepare(movie.path) == "started")
        }

        @Test func theStateCommandsJSON() async {
            let debug = DebugCaptions(
                pipeline: UnavailableCaptions(), store: InMemorySettingsStore(),
                speech: FakeSpeechTranscriber(availability: .needsDownload),
                onDevice: FakeCaptionCleaner(availability: .unavailable(.appleIntelligenceOff)))
            await debug.refresh()
            #expect(debug.currentState() == #"{"cleanup":"onDevice","onDevice":"off","speech":"needsDownload"}"#)
        }

        @Test func theResultCommandsJSON() {
            let cue = CaptionCue(range: MediaRange(start: 1, end: 2.5), text: "Click \"Play\"", kind: .action)
            let result = CaptionResult(transcript: nil, cues: [cue], origin: .actions, notice: .actions)
            #expect(
                DebugCaptions.json(result)
                    == #"{"origin":"actions","notice":"No speech found. Captions describe your clicks and shortcuts.","sent":false,"cues":[{"s":1.0,"e":2.5,"t":"Click \"Play\""}]}"#
            )
        }
    #endif
}
