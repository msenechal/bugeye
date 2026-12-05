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
        /// Bumped by each refresh, so a read that finishes after a newer one started is dropped (review of #51).
        private var generation = 0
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

        /// The last read (one call behind; also read once at launch), and a new read started.
        func state() -> String {
            Task { await refresh() }
            return currentState()
        }

        func currentState() -> String {
            let cleanup = CaptionSettings.load(from: store).engine.rawValue
            return "{\"cleanup\":\"\(cleanup)\",\"onDevice\":\"\(onDeviceState)\",\"speech\":\"\(speechState)\"}"
        }

        func refresh() async {
            generation += 1
            let started = generation
            let speech = speech
            let onDevice = onDevice
            let (cleaner, model) = await Task.detached {
                (await onDevice.availability(), await speech.availability())
            }.value
            guard generation == started else { return }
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

        /// `<absolute movie path> [<absolute timeline path>]`. Paths may hold spaces (every recording's name does, and
        /// timelines live under "Application Support"): the timeline starts at the first " /" (final review of #51).
        static func paths(_ arguments: String) -> (movie: String, timeline: String?)? {
            let line = arguments.trimmingCharacters(in: .whitespaces)
            guard line.hasPrefix("/") else { return nil }
            guard let split = line.range(of: " /") else { return (line, nil) }
            let movie = String(line[..<split.lowerBound]).trimmingCharacters(in: .whitespaces)
            let timeline = String(line[line.index(after: split.lowerBound)...]).trimmingCharacters(in: .whitespaces)
            return (movie, timeline)
        }

        func prepare(_ arguments: String) -> String {
            guard let paths = Self.paths(arguments), FileManager.default.fileExists(atPath: paths.movie) else {
                return "error: movie path"
            }
            let movie = URL(fileURLWithPath: paths.movie)
            var timeline: TimelineFile?
            if let path = paths.timeline {
                guard let data = FileManager.default.contents(atPath: path), let file = try? TimelineReader.read(data)
                else { return "error: timeline" }
                timeline = file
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
