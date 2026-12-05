import BugeyeCore
import Foundation
import Synchronization

/// A scripted `CaptionCleaning` (captions §6): availability, then one answer per `clean` call in order; once the
/// script is used up, each chunk comes back as its draft with every text uppercased (an answer the validator keeps).
/// Records every chunk it was given. With a gate, each `clean` waits on it after recording, and a cancelled wait
/// throws `.cancelled`.
public final class FakeCaptionCleaner: CaptionCleaning {
    public typealias Answer = Result<[CaptionSpan], CleanupFailure>

    private struct State {
        var availability: CleanerAvailability
        var answers: [Answer]
        var chunks: [CleanupChunk] = []
        var availabilityCalls = 0
    }

    private let state: Mutex<State>
    private let gate: FakeGate?

    public init(availability: CleanerAvailability = .ready, answers: [Answer] = [], gate: FakeGate? = nil) {
        state = Mutex(State(availability: availability, answers: answers))
        self.gate = gate
    }

    public var chunks: [CleanupChunk] { state.withLock { $0.chunks } }
    public var availabilityCalls: Int { state.withLock { $0.availabilityCalls } }

    public func enqueue(_ answer: Answer) { state.withLock { $0.answers.append(answer) } }

    public func availability() async -> CleanerAvailability {
        state.withLock {
            $0.availabilityCalls += 1
            return $0.availability
        }
    }

    public func clean(_ chunk: CleanupChunk) async throws(CleanupFailure) -> [CaptionSpan] {
        let answer: Answer? = state.withLock {
            $0.chunks.append(chunk)
            return $0.answers.isEmpty ? nil : $0.answers.removeFirst()
        }
        if let gate {
            do { try await gate.wait() } catch { throw .cancelled }
        }
        if let answer { return try answer.get() }
        return Self.uppercased(chunk)
    }

    /// The default answer: the chunk's draft, each text uppercased.
    public static func uppercased(_ chunk: CleanupChunk) -> [CaptionSpan] {
        chunk.draft.map { CaptionSpan(firstWord: $0.firstWord, lastWord: $0.lastWord, text: $0.text.uppercased()) }
    }
}
