import Foundation

/// The words on screen in a recording (captions §5.3, S8): OCR of frames at the given source times. Captions-owned.
/// Slow: never on the main actor. Returns what it read by the time it is cancelled.
public protocol ScreenTextSource: Sendable {
    /// Recognised lines, in frame order, then reading order. Lines below 0.5 confidence are already dropped.
    func lines(movie: URL, times: [Double]) async -> [String]
}
