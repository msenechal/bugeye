import BugeyeCore
import Foundation
import Synchronization

/// Returns scripted results after scripted stages (contracts §4.6, plan P8): the results in order, then the last one
/// again (`.noSpeech` with no cues when none was scripted). With a gate, each call waits on it after recording its
/// request and reporting its stages, so a test can hold a result and check late arrivals; a call cancelled while held
/// returns `CaptionResult.cancelled` (N26).
public final class FakeCaptionPreparer: CaptionPreparing {
    private struct State {
        var results: [CaptionResult]
        var requests: [CaptionRequest] = []
    }

    private let state: Mutex<State>
    private let stages: [CaptionStage]
    private let gate: FakeGate?

    public init(results: [CaptionResult] = [], stages: [CaptionStage] = [], gate: FakeGate? = nil) {
        state = Mutex(State(results: results))
        self.stages = stages
        self.gate = gate
    }

    public var requests: [CaptionRequest] { state.withLock { $0.requests } }

    public func prepare(_ request: CaptionRequest, progress: @escaping @Sendable (CaptionStage) -> Void) async
        -> CaptionResult
    {
        let result: CaptionResult = state.withLock { state in
            state.requests.append(request)
            if state.results.count > 1 { return state.results.removeFirst() }
            return state.results.first
                ?? CaptionResult(transcript: nil, cues: [], origin: .none, notice: .noSpeech)
        }
        for stage in stages { progress(stage) }
        if let gate {
            do { try await gate.wait() } catch { return .cancelled }
        }
        return Task.isCancelled ? .cancelled : result
    }
}
