import Foundation

// The captions seam (contracts §4.3, N10): the captions epic implements it (`CaptionPipeline`), the timeline calls it.
// Every user-visible string here is settled by the contracts spec (N19, N20, N25), character for character.

public struct CaptionRequest: Sendable {
    public var movie: URL
    public var capture: CaptureID
    public var duration: Double
    public var timeline: TimelineFile?
    /// A cached transcript: when set, nothing is transcribed again (Redo Captions).
    public var transcript: SpeechTranscript?

    public init(
        movie: URL, capture: CaptureID, duration: Double, timeline: TimelineFile?, transcript: SpeechTranscript? = nil
    ) {
        self.movie = movie
        self.capture = capture
        self.duration = duration
        self.timeline = timeline
        self.transcript = transcript
    }
}

public enum CaptionStage: Hashable, Sendable {
    case downloadingModel(fraction: Double?)
    case readingScreen
    case transcribing(fraction: Double)
    case cleaning(fraction: Double)
}

public enum ClaudeFallbackReason: String, Hashable, Sendable {
    case noKey, keyRejected, unreachable, refused, declined, unusable

    /// "no API key is saved", "the API key was rejected", "Anthropic couldn't be reached", "Anthropic refused the
    /// request", "Claude declined", "Claude's answer couldn't be used"
    public var phrase: String {
        switch self {
        case .noKey: "no API key is saved"
        case .keyRejected: "the API key was rejected"
        case .unreachable: "Anthropic couldn't be reached"
        case .refused: "Anthropic refused the request"
        case .declined: "Claude declined"
        case .unusable: "Claude's answer couldn't be used"
        }
    }
}

public enum OnDeviceFallbackReason: String, Hashable, Sendable {
    case appleIntelligenceOff, notSupported, notReady, failed, busy

    /// "Apple Intelligence is off", "this Mac can't run Apple Intelligence", "Apple Intelligence is still getting
    /// ready", "the on-device model couldn't clean them up", "Apple Intelligence was busy" (N25)
    public var phrase: String {
        switch self {
        case .appleIntelligenceOff: "Apple Intelligence is off"
        case .notSupported: "this Mac can't run Apple Intelligence"
        case .notReady: "Apple Intelligence is still getting ready"
        case .failed: "the on-device model couldn't clean them up"
        case .busy: "Apple Intelligence was busy"
        }
    }
}

/// The one line the window shows under the captions lane (N10). `message` strings are settled here, character for
/// character; `<a>`, `<b>` are the phrases above.
public enum CaptionNotice: Hashable, Sendable {
    /// "Captions cleaned up by Claude. Sent: transcript text and matching on-screen words."
    case cleanedByClaude
    /// "Captions cleaned up on this Mac."
    case cleanedOnDevice
    /// "Claude couldn't clean up the captions (<a>), so this Mac did."
    case claudeFellBack(ClaudeFallbackReason)
    /// "Captions are the raw transcript (<b>)." — or with a Claude reason first: "(<a>; <b>)."
    case raw(claude: ClaudeFallbackReason?, onDevice: OnDeviceFallbackReason)
    /// "Some captions are the raw transcript (<b>)." — or with a Claude reason first: "(<a>; <b>)." (N20)
    case partlyRaw(claude: ClaudeFallbackReason?, onDevice: OnDeviceFallbackReason)
    /// "No speech found. Captions describe your clicks and shortcuts."
    case actions
    /// "No speech found."
    case noSpeech
    /// "Speech transcription isn't available on this Mac."
    case transcriptionUnavailable
    /// "The English speech model couldn't be downloaded. Check your connection, then use ⋯ → Redo Captions."
    case modelDownloadFailed
    /// "Couldn't transcribe this recording."
    case transcriptionFailed

    public var message: String {
        switch self {
        case .cleanedByClaude:
            "Captions cleaned up by Claude. Sent: transcript text and matching on-screen words."
        case .cleanedOnDevice:
            "Captions cleaned up on this Mac."
        case .claudeFellBack(let a):
            "Claude couldn't clean up the captions (\(a.phrase)), so this Mac did."
        case .raw(let a, let b):
            "Captions are the raw transcript (\(Self.reasons(a, b)))."
        case .partlyRaw(let a, let b):
            "Some captions are the raw transcript (\(Self.reasons(a, b)))."
        case .actions:
            "No speech found. Captions describe your clicks and shortcuts."
        case .noSpeech:
            "No speech found."
        case .transcriptionUnavailable:
            "Speech transcription isn't available on this Mac."
        case .modelDownloadFailed:
            "The English speech model couldn't be downloaded. Check your connection, then use ⋯ → Redo Captions."
        case .transcriptionFailed:
            "Couldn't transcribe this recording."
        }
    }

    /// "<b>", or "<a>; <b>" with a Claude reason.
    private static func reasons(_ claude: ClaudeFallbackReason?, _ onDevice: OnDeviceFallbackReason) -> String {
        guard let claude else { return onDevice.phrase }
        return "\(claude.phrase); \(onDevice.phrase)"
    }
}

public struct CaptionResult: Hashable, Sendable {
    /// The transcript used (for the cache); nil when transcription didn't run or failed.
    public var transcript: SpeechTranscript?
    public var cues: [CaptionCue]
    public var origin: CaptionOrigin
    public var notice: CaptionNotice
    /// At least one request body was handed to `LLMClient.send` during this preparation (N20). A `noKey` fallback
    /// sends nothing; a request that then failed still counts.
    public var sentToClaude: Bool

    public init(
        transcript: SpeechTranscript?, cues: [CaptionCue], origin: CaptionOrigin, notice: CaptionNotice,
        sentToClaude: Bool = false
    ) {
        self.transcript = transcript
        self.cues = cues
        self.origin = origin
        self.notice = notice
        self.sentToClaude = sentToClaude
    }

    /// What `prepare` returns at once when its task is cancelled; the caller discards it (N26, plan P6).
    public static let cancelled = CaptionResult(
        transcript: nil, cues: [], origin: .none, notice: .transcriptionFailed, sentToClaude: false)

    /// What the window shows (N20): `notice.message`, plus " Sent to Claude: transcript text and matching on-screen
    /// words." when `sentToClaude` and the notice isn't `.cleanedByClaude`.
    /// E.g. "Claude couldn't clean up the captions (Claude's answer couldn't be used), so this Mac did. Sent to Claude:
    /// transcript text and matching on-screen words."
    public var message: String {
        guard sentToClaude, notice != .cleanedByClaude else { return notice.message }
        return notice.message + " Sent to Claude: transcript text and matching on-screen words."
    }
}

/// Turns a recording into a caption track (N10). Never throws. On task cancellation it returns at once
/// `CaptionResult(transcript: nil, cues: [], origin: .none, notice: .transcriptionFailed, sentToClaude: false)`, which
/// the caller discards (N26). Slow: never blocks the main actor.
public protocol CaptionPreparing: Sendable {
    func prepare(_ request: CaptionRequest, progress: @escaping @Sendable (CaptionStage) -> Void) async -> CaptionResult
}

/// What the shell uses until the captions wiring installs the real pipeline (§4.7): no cues, origin `.none`, notice
/// `.transcriptionUnavailable`.
public struct UnavailableCaptions: CaptionPreparing {
    public init() {}

    public func prepare(_ request: CaptionRequest, progress: @escaping @Sendable (CaptionStage) -> Void) async
        -> CaptionResult
    {
        if Task.isCancelled { return .cancelled }
        return CaptionResult(transcript: nil, cues: [], origin: .none, notice: .transcriptionUnavailable)
    }
}
