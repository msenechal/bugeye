import BugeyeCore
import Foundation

/// Turns a recording into a caption track (captions §5.1–§5.2, contracts `CaptionPreparing`). Portable: every
/// fallback is decided here and tested on Linux (S2). Runs off the main actor; never throws; a cancelled run returns
/// `CaptionResult.cancelled` at once (N26).
public struct CaptionPipeline: CaptionPreparing {
    public typealias Sleep = @Sendable (Duration) async throws -> Void

    /// The longest the on-screen reading may take; what is read by then is used (§5.1).
    public static let screenBudget: Duration = .seconds(15)
    /// The wait before a busy on-device chunk is tried again (S17).
    public static let busyRetryDelay: Duration = .seconds(2)

    private let speech: any SpeechTranscribing
    private let onDevice: any CaptionCleaning
    private let claude: any CaptionCleaning
    private let screen: any ScreenTextSource
    private let motion: any MotionEngine
    private let settings: any SettingsStore
    private let log: @Sendable (String) -> Void
    private let screenBudget: Duration
    private let sleep: Sleep

    public init(
        speech: any SpeechTranscribing, onDevice: any CaptionCleaning, claude: any CaptionCleaning,
        screen: any ScreenTextSource, motion: any MotionEngine, settings: any SettingsStore,
        log: @escaping @Sendable (String) -> Void, screenBudget: Duration = CaptionPipeline.screenBudget,
        sleep: @escaping Sleep = { try await Task.sleep(for: $0) }
    ) {
        self.speech = speech
        self.onDevice = onDevice
        self.claude = claude
        self.screen = screen
        self.motion = motion
        self.settings = settings
        self.log = log
        self.screenBudget = screenBudget
        self.sleep = sleep
    }

    public func prepare(_ request: CaptionRequest, progress: @escaping @Sendable (CaptionStage) -> Void) async
        -> CaptionResult
    {
        if Task.isCancelled { return .cancelled }
        let options = CaptionSettings.load(from: settings)
        log("prepare \(request.capture) cleanup=\(options.engine.rawValue)")

        // 1. Transcript.
        var transcript: SpeechTranscript?
        var notice: CaptionNotice?
        var vocabulary = VocabularyBuilder.build(timeline: request.timeline, ocrLines: [])
        if let cached = request.transcript {
            transcript = cached
        } else {
            switch await speech.availability() {
            case .unsupported:
                notice = .transcriptionUnavailable
            case .ready, .needsDownload:
                if Task.isCancelled { return .cancelled }
                progress(.readingScreen)
                let lines = await readScreen(request)
                if Task.isCancelled { return .cancelled }
                vocabulary = VocabularyBuilder.build(timeline: request.timeline, ocrLines: lines)
                let started = ContinuousClock.now
                do {
                    transcript = try await speech.transcribe(
                        movie: request.movie, vocabulary: vocabulary.local, progress: progress)
                    log("transcribed \(transcript?.words.count ?? 0) words in \(Self.milliseconds(since: started)) ms")
                } catch {
                    switch error {
                    case .cancelled: return .cancelled
                    case .downloadFailed: notice = .modelDownloadFailed
                    case .unsupported: notice = .transcriptionUnavailable
                    case .failed: notice = .transcriptionFailed
                    }
                    log("transcription failed \(Self.caseName(error))")
                }
            }
        }
        if Task.isCancelled { return .cancelled }

        // 2. No words.
        guard let transcript, transcript.hasSpeech else {
            if options.describeActions, let timeline = request.timeline {
                let actions = motion.actionCaptions(timeline: timeline, duration: request.duration)
                if !actions.isEmpty {
                    return finish(
                        CaptionResult(
                            transcript: transcript, cues: actions, origin: .actions, notice: notice ?? .actions))
                }
            }
            return finish(CaptionResult(transcript: transcript, cues: [], origin: .none, notice: notice ?? .noSpeech))
        }

        // 3. Draft, 4. cleanup.
        let draft = motion.draftSpans(transcript)
        let spoken = transcript.words.map(\.text)
        let claudeVocabulary = options.engine == .claude ? vocabulary.forClaude(transcript: spoken) : []
        log("vocabulary local=\(vocabulary.local.count) claude=\(claudeVocabulary.count)")
        var cleanup = Cleanup(
            transcript: transcript, vocabulary: vocabulary, claudeVocabulary: claudeVocabulary, progress: progress)
        guard await cleanup.run(draft, engine: options.engine, pipeline: self) else { return .cancelled }
        if Task.isCancelled { return .cancelled }

        // 5. Cues.
        let cues = motion.timedCues(cleanup.spans, transcript: transcript, duration: request.duration)
        let (origin, outcomeNotice) = cleanup.outcome(engine: options.engine)
        return finish(
            CaptionResult(
                transcript: transcript, cues: cues, origin: origin, notice: outcomeNotice,
                sentToClaude: cleanup.sentToClaude))
    }

    private func finish(_ result: CaptionResult) -> CaptionResult {
        log("result origin=\(result.origin.rawValue) cues=\(result.cues.count) sent=\(result.sentToClaude)")
        return result
    }

    /// OCR of the keyframes, at most `screenBudget`; what was read by then is used.
    private func readScreen(_ request: CaptionRequest) async -> [String] {
        let times = VocabularyBuilder.keyframeTimes(timeline: request.timeline, duration: request.duration)
        let started = ContinuousClock.now
        let screen = screen
        let reader = Task { await screen.lines(movie: request.movie, times: times) }
        let budget = screenBudget
        let sleep = sleep
        let timer = Task {
            try? await sleep(budget)
            reader.cancel()
        }
        let lines = await withTaskCancellationHandler {
            await reader.value
        } onCancel: {
            reader.cancel()
        }
        timer.cancel()
        log("screen \(lines.count) lines \(Self.milliseconds(since: started)) ms")
        return lines
    }

    // MARK: Cleanup (§5.2)

    enum ChunkOutcome { case claude, onDevice, raw }

    struct Cleanup {
        let transcript: SpeechTranscript
        let vocabulary: ScreenVocabulary
        let claudeVocabulary: [String]
        let progress: @Sendable (CaptionStage) -> Void
        var spans: [CaptionSpan] = []
        var outcomes: [ChunkOutcome] = []
        var claudeReason: ClaudeFallbackReason?
        var onDeviceReason: OnDeviceFallbackReason?
        var sentToClaude = false
        /// The on-device model's availability, asked once (nil until then).
        var onDeviceAvailability: CleanerAvailability?

        /// False when cancelled.
        mutating func run(_ draft: [CaptionSpan], engine: CaptionCleanupEngine, pipeline: CaptionPipeline) async
            -> Bool
        {
            progress(.cleaning(fraction: 0))
            var pending = CleanupChunker.chunks(draft, limits: engine == .claude ? .claude : .onDevice)
            var claudeFailed = engine != .claude
            var done = 0
            var total = pending.count
            while !pending.isEmpty {
                if Task.isCancelled { return false }
                let chunkSpans = pending.removeFirst()
                let index = done + 1
                if !claudeFailed {
                    let chunk = CleanupChunker.chunk(chunkSpans, transcript: transcript, vocabulary: claudeVocabulary)
                    switch await pipeline.cleanWithClaude(chunk) {
                    case .success(let cleaned):
                        sentToClaude = true
                        pipeline.log("chunk \(index)/\(total) claude ok")
                        append(cleaned, .claude)
                    case .failure(.cancelled):
                        return false
                    case .failure(let failure):
                        // Anything but a missing key means a body reached `send` (plan P3).
                        if CaptionPipeline.claudeReason(for: failure) != .noKey { sentToClaude = true }
                        pipeline.log("chunk \(index)/\(total) claude \(failure.logName)")
                        claudeReason = CaptionPipeline.claudeReason(for: failure)
                        claudeFailed = true
                        // This chunk and every later one go on device, chunked for the on-device model (ruling R1).
                        let rest = ([chunkSpans] + pending).flatMap { $0 }
                        pending = CleanupChunker.chunks(rest, limits: .onDevice)
                        total = done + pending.count
                        continue
                    }
                } else {
                    guard await cleanOnDevice(chunkSpans, index: index, total: total, pipeline: pipeline) else {
                        return false
                    }
                }
                done += 1
                progress(.cleaning(fraction: Double(done) / Double(max(total, 1))))
            }
            return true
        }

        mutating func append(_ cleaned: [CaptionSpan], _ outcome: ChunkOutcome) {
            spans += cleaned
            outcomes.append(outcome)
        }

        mutating func raw(_ draft: [CaptionSpan], _ reason: OnDeviceFallbackReason) {
            if onDeviceReason == nil { onDeviceReason = reason }
            append(draft, .raw)
        }

        /// False when cancelled.
        mutating func cleanOnDevice(_ draft: [CaptionSpan], index: Int, total: Int, pipeline: CaptionPipeline) async
            -> Bool
        {
            if onDeviceAvailability == nil { onDeviceAvailability = await pipeline.onDevice.availability() }
            if case .unavailable(let reason)? = onDeviceAvailability {
                raw(draft, reason)
                return true
            }
            let chunk = CleanupChunker.chunk(
                draft, transcript: transcript, vocabulary: vocabulary.local(forChunk: Self.words(draft, transcript)))
            var result = await pipeline.cleanOnDevice(chunk)
            if case .failure(.busy) = result {
                pipeline.log("chunk \(index)/\(total) onDevice busy")
                do { try await pipeline.sleep(CaptionPipeline.busyRetryDelay) } catch { return false }
                if Task.isCancelled { return false }
                result = await pipeline.cleanOnDevice(chunk)
                if case .failure(.busy) = result {
                    pipeline.log("chunk \(index)/\(total) onDevice busy")
                    raw(draft, .busy)
                    return true
                }
            }
            switch result {
            case .success(let cleaned):
                pipeline.log("chunk \(index)/\(total) onDevice ok")
                append(cleaned, .onDevice)
            case .failure(.cancelled):
                return false
            case .failure(.tooLong) where draft.count > 1:
                pipeline.log("chunk \(index)/\(total) onDevice tooLong")
                let middle = draft.count / 2
                for half in [Array(draft[..<middle]), Array(draft[middle...])] {
                    if Task.isCancelled { return false }
                    let halfChunk = CleanupChunker.chunk(
                        half, transcript: transcript,
                        vocabulary: vocabulary.local(forChunk: Self.words(half, transcript)))
                    switch await pipeline.cleanOnDevice(halfChunk) {
                    case .success(let cleaned):
                        pipeline.log("chunk \(index)/\(total) onDevice ok")
                        append(cleaned, .onDevice)
                    case .failure(.cancelled):
                        return false
                    case .failure(let failure):
                        pipeline.log("chunk \(index)/\(total) onDevice \(failure.logName)")
                        raw(half, failure == .busy ? .busy : .failed)
                    }
                }
            case .failure(let failure):
                pipeline.log("chunk \(index)/\(total) onDevice \(failure.logName)")
                raw(draft, .failed)
            }
            return true
        }

        static func words(_ spans: [CaptionSpan], _ transcript: SpeechTranscript) -> [String] {
            guard let first = spans.first?.firstWord, let last = spans.last?.lastWord, first <= last else { return [] }
            return transcript.words[first...last].map(\.text)
        }

        /// Origin and notice over all chunks (§5.2's table).
        func outcome(engine: CaptionCleanupEngine) -> (CaptionOrigin, CaptionNotice) {
            let anyClaude = outcomes.contains(.claude)
            let anyOnDevice = outcomes.contains(.onDevice)
            let anyRaw = outcomes.contains(.raw)
            if anyRaw, let onDeviceReason {
                if anyClaude || anyOnDevice {
                    return (.mixed, .partlyRaw(claude: claudeReason, onDevice: onDeviceReason))
                }
                return (.raw, .raw(claude: claudeReason, onDevice: onDeviceReason))
            }
            if let claudeReason { return (anyClaude ? .mixed : .onDevice, .claudeFellBack(claudeReason)) }
            if anyClaude { return (.claude, .cleanedByClaude) }
            return (.onDevice, .cleanedOnDevice)
        }

    }

    /// §5.2's mapping, with S21: a 400 that the AI pane would call "couldn't reach" is a malformed request.
    public static func claudeReason(for failure: CleanupFailure) -> ClaudeFallbackReason {
        switch failure {
        case .missingKey, .llm(.missingKey): return .noKey
        case .llm(.refused): return .declined
        case .llm(.truncated), .llm(.decoding), .unusable: return .unusable
        case .llm(let error):
            switch AIKeyStatus.afterTest(.failure(error)) {
            case .rejected: return .keyRejected
            case .refused: return .refused
            case .unreachable:
                if case .http(400, _, _, _) = error { return .unusable }
                return .unreachable
            default: return .unusable
            }
        case .tooLong, .busy, .failed, .cancelled: return .unusable
        }
    }

    /// One Claude request; the answer must pass the validator.
    func cleanWithClaude(_ chunk: CleanupChunk) async -> Result<[CaptionSpan], CleanupFailure> {
        do {
            let spans = try await claude.clean(chunk)
            return CleanupValidator.isValid(spans, for: chunk) ? .success(spans) : .failure(.unusable)
        } catch {
            return .failure(Task.isCancelled ? .cancelled : error)
        }
    }

    /// One on-device attempt; a rejected answer is `.failed`.
    func cleanOnDevice(_ chunk: CleanupChunk) async -> Result<[CaptionSpan], CleanupFailure> {
        do {
            let spans = try await onDevice.clean(chunk)
            return CleanupValidator.isValid(spans, for: chunk) ? .success(spans) : .failure(.failed)
        } catch {
            return .failure(Task.isCancelled ? .cancelled : error)
        }
    }

    static func milliseconds(since start: ContinuousClock.Instant) -> Int {
        let elapsed = ContinuousClock.now - start
        return Int(elapsed.components.seconds * 1000 + elapsed.components.attoseconds / 1_000_000_000_000_000)
    }

    /// The case name only (S18).
    static func caseName(_ failure: SpeechFailure) -> String {
        switch failure {
        case .unsupported: "unsupported"
        case .downloadFailed: "downloadFailed"
        case .failed: "failed"
        case .cancelled: "cancelled"
        }
    }
}
