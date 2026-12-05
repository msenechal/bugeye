import AVFoundation
import BugeyeCore
import CoreMedia
import Foundation
import Speech
import os

/// On-device English transcription with `SpeechTranscriber` (captions §5.4, S11, S13, S20, S24). One instance is
/// shared by the pipeline and the Captions pane, so they share its single model download.
public final class AppleSpeechTranscriber: SpeechTranscribing {
    static let english = Locale(identifier: "en-US")
    static let logger = Logger(subsystem: CaptureFolders.bundleID, category: "captions")

    private let download = SpeechModelDownload()

    public init() {}

    public func availability() async -> SpeechAvailability { await Self.availability() }

    /// `SpeechTranscriber.isAvailable` false, or no equivalent of en-US → unsupported; installed → ready; else
    /// needsDownload. `SpeechProbe` uses this too.
    public static func availability() async -> SpeechAvailability {
        guard SpeechTranscriber.isAvailable else { return .unsupported }
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: english) else { return .unsupported }
        let installed = await SpeechTranscriber.installedLocales
        let wanted = locale.identifier(.bcp47)
        return installed.contains { $0.identifier(.bcp47) == wanted } ? .ready : .needsDownload
    }

    public func downloadState() async -> SpeechDownloadState { await download.state() }

    public func downloadModel() async throws(SpeechFailure) {
        guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Self.english) else {
            throw .unsupported
        }
        try await awaitDownload(locale: locale, progress: { _ in })
    }

    static func makeTranscriber(_ locale: Locale) -> SpeechTranscriber {
        SpeechTranscriber(
            locale: locale, transcriptionOptions: [], reportingOptions: [],
            attributeOptions: [.audioTimeRange, .transcriptionConfidence])
    }

    /// Starts or joins the shared download and waits for it, reporting its fraction; cancellable.
    private func awaitDownload(locale: Locale, progress: @escaping @Sendable (CaptionStage) -> Void)
        async throws(SpeechFailure)
    {
        let task = await download.start(locale: locale)
        while await download.isRunning {
            if Task.isCancelled { throw .cancelled }
            if case .downloading(let fraction) = await download.state() {
                progress(.downloadingModel(fraction: fraction))
            }
            try? await Task.sleep(for: .milliseconds(250))
        }
        guard await task.value else { throw .downloadFailed }
    }

    @concurrent public func transcribe(
        movie: URL, vocabulary: [String], progress: @escaping @Sendable (CaptionStage) -> Void
    ) async throws(SpeechFailure) -> SpeechTranscript {
        guard SpeechTranscriber.isAvailable,
            let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Self.english)
        else { throw .unsupported }
        if Task.isCancelled { throw .cancelled }
        // No audio is an empty transcript at once, before any download (S11; final review of #48, I2).
        switch await MovieAudioReader.audio(in: movie) {
        case .none: return SpeechTranscript(words: [])
        case .unreadable: throw .failed("unreadable")
        case .present: break
        }
        let probe = Self.makeTranscriber(locale)
        let needsAssets: Bool
        do {
            needsAssets = try await AssetInventory.assetInstallationRequest(supporting: [probe]) != nil
        } catch {
            throw .downloadFailed
        }
        if needsAssets {
            progress(.downloadingModel(fraction: nil))
            try await awaitDownload(locale: locale, progress: progress)
        }
        if Task.isCancelled { throw .cancelled }
        let duration = (try? await AVURLAsset(url: movie).load(.duration).seconds) ?? 0
        let deadline = max(120, 2 * (duration.isFinite ? duration : 0))
        let started = ContinuousClock.now
        do {
            let runs = try await Self.recognize(
                movie: movie, locale: locale, vocabulary: vocabulary, duration: duration, deadline: deadline,
                progress: progress)
            let words = SpeechWords.words(from: runs)
            let elapsed = ContinuousClock.now - started
            Self.logger.notice(
                "speech \(words.count, privacy: .public) words in \(elapsed.components.seconds, privacy: .public) s")
            return SpeechTranscript(words: words)
        } catch let failure as SpeechFailure {
            throw failure
        } catch {
            if Task.isCancelled { throw .cancelled }
            throw .failed("recognition")
        }
    }

    final class Flag: Sendable {
        private let value = OSAllocatedUnfairLock(initialState: false)
        var isSet: Bool { value.withLock { $0 } }
        func set() { value.withLock { $0 = true } }
    }

    /// Feeds the movie's audio to a `SpeechAnalyzer` and collects the final results' runs. Every way out finishes the
    /// analyzer and stops the feeder and the collector (final review of #48, I3); a deadline reads as `timeout` and a
    /// reader failure as `recognition`, never as a short transcript (I1, I4).
    private static func recognize(
        movie: URL, locale: Locale, vocabulary: [String], duration: Double, deadline: Double,
        progress: @escaping @Sendable (CaptionStage) -> Void
    ) async throws -> [SpeechRun] {
        let transcriber = makeTranscriber(locale)
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        guard let format = await SpeechAnalyzer.bestAvailableAudioFormat(compatibleWith: [transcriber]) else {
            throw SpeechFailure.failed("format")
        }
        if !vocabulary.isEmpty {
            let context = AnalysisContext()
            context.contextualStrings[.general] = vocabulary
            try? await analyzer.setContext(context)
        }
        let timedOut = Flag()
        let readFailed = Flag()
        let collector = Task { () throws -> [SpeechRun] in
            var runs: [SpeechRun] = []
            for try await result in transcriber.results where result.isFinal {
                let found = Self.runs(result.text)
                runs += found
                if duration > 0, let end = found.compactMap(\.range?.end).max() {
                    progress(.transcribing(fraction: min(1, end / duration)))
                }
            }
            return runs
        }
        let (inputs, builder) = AsyncStream<AnalyzerInput>.makeStream()
        let feeder = Task.detached {
            defer { builder.finish() }
            do {
                _ = try await MovieAudioReader.read(movie, format: format) { buffer in
                    builder.yield(AnalyzerInput(buffer: buffer))
                }
            } catch {
                readFailed.set()
            }
        }
        let timer = Task {
            try await Task.sleep(for: .seconds(deadline))
            timedOut.set()
            feeder.cancel()
            await analyzer.cancelAndFinishNow()
        }
        defer {
            timer.cancel()
            feeder.cancel()
            collector.cancel()
        }
        do {
            return try await withTaskCancellationHandler {
                progress(.transcribing(fraction: 0))
                let last = try await analyzer.analyzeSequence(inputs)
                if timedOut.isSet { throw SpeechFailure.failed("timeout") }
                if Task.isCancelled { throw SpeechFailure.cancelled }
                if readFailed.isSet { throw SpeechFailure.failed("recognition") }
                guard let last else {
                    // No audio reached the analyzer: an empty transcript, not a failure (claude-review of #48).
                    collector.cancel()
                    await analyzer.cancelAndFinishNow()
                    return []
                }
                try await analyzer.finalizeAndFinish(through: last)
                let runs = try await collector.value
                if timedOut.isSet { throw SpeechFailure.failed("timeout") }
                return runs
            } onCancel: {
                feeder.cancel()
                collector.cancel()
                Task { await analyzer.cancelAndFinishNow() }
            }
        } catch {
            await analyzer.cancelAndFinishNow()
            if timedOut.isSet { throw SpeechFailure.failed("timeout") }
            throw error
        }
    }

    /// The runs of one result's attributed text, with their audio time ranges and confidences.
    static func runs(_ text: AttributedString) -> [SpeechRun] {
        text.runs.map { run in
            let range = run.audioTimeRange.map { MediaRange(start: $0.start.seconds, end: $0.end.seconds) }
            return SpeechRun(
                text: String(text[run.range].characters), range: range, confidence: run.transcriptionConfidence)
        }
    }
}

/// The one English model download per process (S20): started by whichever caller comes first, awaited by every
/// caller, its progress readable by the pane.
actor SpeechModelDownload {
    private var running: Task<Bool, Never>?
    private var progress: Progress?
    private var lastFailed = false

    var isRunning: Bool { running != nil }

    func state() -> SpeechDownloadState {
        if running != nil { return .downloading(fraction: progress?.fractionCompleted) }
        return lastFailed ? .failed : .idle
    }

    /// The running download, or a new one.
    func start(locale: Locale) -> Task<Bool, Never> {
        if let running { return running }
        let task = Task { await self.perform(locale: locale) }
        running = task
        return task
    }

    private func perform(locale: Locale) async -> Bool {
        let succeeded: Bool
        do {
            let transcriber = AppleSpeechTranscriber.makeTranscriber(locale)
            if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
                progress = request.progress
                try await request.downloadAndInstall()
            }
            succeeded = true
        } catch {
            succeeded = false
        }
        running = nil
        progress = nil
        lastFailed = !succeeded
        AppleSpeechTranscriber.logger.notice("speech model download \(succeeded ? "ok" : "failed", privacy: .public)")
        return succeeded
    }
}
