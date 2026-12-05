import BugeyeCore
import Foundation
import FoundationModels
import os

@Generable
struct OnDeviceCaptions: Sendable {
    @Guide(description: "The cleaned captions, in order")
    var captions: [OnDeviceCaption]
}

@Generable
struct OnDeviceCaption: Sendable {
    var first: Int
    var last: Int
    var text: String
}

/// Cleans a chunk with Apple's on-device model (captions §5.7, S6, S13): a fresh `LanguageModelSession` per chunk,
/// guided generation, greedy sampling, 30 s. `MacAdapters` can't see `AICore`, so the instructions and the message
/// builder are passed in (the wiring passes `CleanupPrompt.system` and `CleanupPrompt.message(for:)`). Nothing leaves
/// the Mac, so nothing is redacted.
public struct OnDeviceCaptionCleaner: CaptionCleaning {
    public static let timeout: Duration = .seconds(30)
    static let english = Locale(identifier: "en-US")

    private let instructions: String
    private let message: @Sendable (CleanupChunk) -> String

    public init(instructions: String, message: @escaping @Sendable (CleanupChunk) -> String) {
        self.instructions = instructions
        self.message = message
    }

    public func availability() async -> CleanerAvailability {
        let model = SystemLanguageModel.default
        let availability = Self.availability(model.availability)
        guard availability == .ready else { return availability }
        return model.supportsLocale(Self.english) ? .ready : .unavailable(.notSupported)
    }

    /// §5.7's mapping of the SDK's availability.
    static func availability(_ value: SystemLanguageModel.Availability) -> CleanerAvailability {
        switch value {
        case .available: .ready
        case .unavailable(let reason): .unavailable(Self.reason(reason))
        }
    }

    static func reason(_ reason: SystemLanguageModel.Availability.UnavailableReason) -> OnDeviceFallbackReason {
        switch reason {
        case .appleIntelligenceNotEnabled: .appleIntelligenceOff
        case .deviceNotEligible: .notSupported
        case .modelNotReady: .notReady
        @unknown default: .notSupported
        }
    }

    /// §5.7's mapping of a generation error.
    static func failure(_ error: any Error) -> CleanupFailure {
        guard let error = error as? LanguageModelSession.GenerationError else { return .failed }
        switch error {
        case .exceededContextWindowSize: return .tooLong
        case .rateLimited, .concurrentRequests: return .busy
        default: return .failed
        }
    }

    public func clean(_ chunk: CleanupChunk) async throws(CleanupFailure) -> [CaptionSpan] {
        if Task.isCancelled { throw .cancelled }
        let instructions = instructions
        let prompt = message(chunk)
        let work = Task { () -> Result<[CaptionSpan], CleanupFailure> in
            do {
                let session = LanguageModelSession(instructions: instructions)
                let response = try await session.respond(
                    to: prompt, generating: OnDeviceCaptions.self, options: GenerationOptions(sampling: .greedy))
                return .success(
                    response.content.captions.map { CaptionSpan(firstWord: $0.first, lastWord: $0.last, text: $0.text) }
                )
            } catch {
                return .failure(Task.isCancelled ? .cancelled : Self.failure(error))
            }
        }
        // A hard 30 s bound (final review of #48, I5): whichever ends first answers; the model call is cancelled and
        // abandoned if it is still running, so a call that ignores cancellation can't hold the pipeline.
        let outcome = await Self.race(work, timeout: Self.timeout)
        if Task.isCancelled { throw .cancelled }
        return try outcome.get()
    }

    /// The work's result, or `.failed` after `timeout`, or `.cancelled` when the caller is cancelled; never waits for
    /// the work past that.
    static func race(_ work: Task<Result<[CaptionSpan], CleanupFailure>, Never>, timeout: Duration) async
        -> Result<[CaptionSpan], CleanupFailure>
    {
        await race(work) { try? await Task.sleep(for: timeout) }
    }

    /// The race with its timer injected: `.failed` as soon as `timer` returns (tests decide when, rather than
    /// measuring wall-clock time on a loaded runner).
    static func race(
        _ work: Task<Result<[CaptionSpan], CleanupFailure>, Never>, timer: @escaping @Sendable () async -> Void
    ) async -> Result<[CaptionSpan], CleanupFailure> {
        let once = OnceBox()
        let outcome = await withTaskCancellationHandler {
            await withCheckedContinuation {
                (continuation: CheckedContinuation<Result<[CaptionSpan], CleanupFailure>, Never>) in
                once.set(continuation)
                Task { once.resume(await work.value) }
                once.timer = Task {
                    await timer()
                    once.resume(.failure(.failed))
                }
            }
        } onCancel: {
            once.resume(.failure(.cancelled))
        }
        work.cancel()
        once.timer?.cancel()
        return outcome
    }

    /// Resumes a continuation once, whoever comes first; a resume before the continuation is set is kept for it.
    final class OnceBox: Sendable {
        private struct State {
            var continuation: CheckedContinuation<Result<[CaptionSpan], CleanupFailure>, Never>?
            var early: Result<[CaptionSpan], CleanupFailure>?
            var done = false
        }
        private let state = OSAllocatedUnfairLock(initialState: State())
        private let timerTask = OSAllocatedUnfairLock<Task<Void, Never>?>(initialState: nil)

        /// The timeout's task, cancelled once the race is decided (claude-review of #48).
        var timer: Task<Void, Never>? {
            get { timerTask.withLock { $0 } }
            set { timerTask.withLock { $0 = newValue } }
        }

        func set(_ continuation: CheckedContinuation<Result<[CaptionSpan], CleanupFailure>, Never>) {
            let early: Result<[CaptionSpan], CleanupFailure>? = state.withLock { state in
                if let early = state.early {
                    state.done = true
                    state.early = nil
                    return early
                }
                state.continuation = continuation
                return nil
            }
            if let early { continuation.resume(returning: early) }
        }

        func resume(_ result: Result<[CaptionSpan], CleanupFailure>) {
            let continuation: CheckedContinuation<Result<[CaptionSpan], CleanupFailure>, Never>? = state.withLock {
                state in
                guard !state.done else { return nil }
                guard let continuation = state.continuation else {
                    if state.early == nil { state.early = result }
                    return nil
                }
                state.done = true
                state.continuation = nil
                return continuation
            }
            continuation?.resume(returning: result)
        }
    }
}
