#if DEBUG
    import AICore
    import AVFoundation
    import BugeyeCore
    import Foundation

    /// The captions debug commands (captions §5.8): `captions.state`, `captions.prepare <movie> [<timeline>]`,
    /// `captions.result`. Handlers are synchronous: `captions.state` answers the last read and starts a new one.
    @MainActor
    final class DebugCaptions {
        private let pipeline: any CaptionPreparing
        private let store: any SettingsStore
        private let speech: any SpeechTranscribing
        private let onDevice: any CaptionCleaning
        private var onDeviceState = "notReady"
        private var speechState = "needsDownload"
        private var running: Task<Void, Never>?
        private(set) var result: CaptionResult?

        init(
            pipeline: any CaptionPreparing, store: any SettingsStore, speech: any SpeechTranscribing,
            onDevice: any CaptionCleaning
        ) {
            self.pipeline = pipeline
            self.store = store
            self.speech = speech
            self.onDevice = onDevice
        }

        static func register(_ context: AppContext, debug: DebugCaptions) {
            context.retain(debug)
            context.debugCommands.register("captions.state") { [weak debug] _ in debug?.state() ?? "{}" }
            context.debugCommands.register("captions.prepare") { [weak debug] arguments in
                debug?.prepare(arguments) ?? "error"
            }
            context.debugCommands.register("captions.result") { [weak debug] _ in debug?.resultLine() ?? "none" }
            context.onLaunch { [weak debug] in Task { await debug?.refresh() } }
        }

        func state() -> String {
            Task { await refresh() }
            let cleanup = CaptionSettings.load(from: store).engine.rawValue
            return "{\"cleanup\":\"\(cleanup)\",\"onDevice\":\"\(onDeviceState)\",\"speech\":\"\(speechState)\"}"
        }

        func refresh() async {
            let speech = speech
            let onDevice = onDevice
            let (cleaner, model) = await Task.detached {
                (await onDevice.availability(), await speech.availability())
            }.value
            switch cleaner {
            case .ready, .unavailable(.failed), .unavailable(.busy): onDeviceState = "ready"
            case .unavailable(.appleIntelligenceOff): onDeviceState = "off"
            case .unavailable(.notSupported): onDeviceState = "unsupported"
            case .unavailable(.notReady): onDeviceState = "notReady"
            }
            switch model {
            case .ready: speechState = "ready"
            case .needsDownload: speechState = "needsDownload"
            case .unsupported: speechState = "unsupported"
            }
        }

        /// `<absolute movie path> [<absolute timeline path>]`.
        func prepare(_ arguments: String) -> String {
            let parts = arguments.split(separator: " ").map(String.init)
            guard let moviePath = parts.first, moviePath.hasPrefix("/") else { return "error: movie path" }
            let movie = URL(fileURLWithPath: moviePath)
            let timeline = parts.dropFirst().first.flatMap { path -> TimelineFile? in
                guard let data = FileManager.default.contents(atPath: path) else { return nil }
                return try? TimelineReader.read(data)
            }
            running?.cancel()
            result = nil
            let pipeline = pipeline
            running = Task { [weak self] in
                let duration = (try? await AVURLAsset(url: movie).load(.duration).seconds) ?? 0
                let request = CaptionRequest(movie: movie, capture: CaptureID(), duration: duration, timeline: timeline)
                let result = await pipeline.prepare(request) { _ in }
                guard !Task.isCancelled else { return }
                self?.result = result
                self?.running = nil
            }
            return "started"
        }

        func resultLine() -> String {
            if running != nil { return "running" }
            guard let result else { return "none" }
            return Self.json(result)
        }

        static func json(_ result: CaptionResult) -> String {
            let cues = result.cues.map { cue in
                "{\"s\":\(cue.range.start),\"e\":\(cue.range.end),\"t\":\(quoted(cue.text))}"
            }.joined(separator: ",")
            return
                "{\"origin\":\"\(result.origin.rawValue)\",\"notice\":\(quoted(result.message)),\"sent\":\(result.sentToClaude),\"cues\":[\(cues)]}"
        }

        static func quoted(_ text: String) -> String {
            let data = (try? JSONEncoder().encode(text)) ?? Data("\"\"".utf8)
            return String(decoding: data, as: UTF8.self)
        }
    }
#endif
