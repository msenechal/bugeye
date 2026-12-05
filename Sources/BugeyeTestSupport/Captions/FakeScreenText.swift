import BugeyeCore
import Foundation
import Synchronization

/// A scripted `ScreenTextSource` (captions §6): returns its lines and records the times asked. With a gate, it waits
/// on it first and returns nothing if the wait is cancelled (what a real reader has done by then).
public final class FakeScreenText: ScreenTextSource {
    private let scripted: [String]
    private let gate: FakeGate?
    private let recorded = Mutex<[[Double]]>([])

    public init(lines: [String] = [], gate: FakeGate? = nil) {
        scripted = lines
        self.gate = gate
    }

    /// The `times` of every call.
    public var calls: [[Double]] { recorded.withLock { $0 } }

    public func lines(movie: URL, times: [Double]) async -> [String] {
        recorded.withLock { $0.append(times) }
        if let gate {
            do { try await gate.wait() } catch { return [] }
        }
        return scripted
    }
}
