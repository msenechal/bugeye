import BugeyeCore
import Foundation
import FoundationModels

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
        let outcome: Result<[CaptionSpan], CleanupFailure> = await withTaskGroup(
            of: Result<[CaptionSpan], CleanupFailure>?.self
        ) { group in
            group.addTask {
                do {
                    let session = LanguageModelSession(instructions: instructions)
                    let response = try await session.respond(
                        to: prompt, generating: OnDeviceCaptions.self, options: GenerationOptions(sampling: .greedy))
                    return .success(
                        response.content.captions.map {
                            CaptionSpan(firstWord: $0.first, lastWord: $0.last, text: $0.text)
                        })
                } catch {
                    return .failure(Task.isCancelled ? .cancelled : Self.failure(error))
                }
            }
            group.addTask {
                try? await Task.sleep(for: Self.timeout)
                return Task.isCancelled ? nil : .failure(.failed)
            }
            var first: Result<[CaptionSpan], CleanupFailure>?
            while first == nil, let next = await group.next() { first = next }
            group.cancelAll()
            return first ?? .failure(.cancelled)
        }
        if Task.isCancelled { throw .cancelled }
        return try outcome.get()
    }
}
