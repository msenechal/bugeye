import BugeyeCore
import Foundation

/// What opening a recording needs to know about its movie (spec §5.1 step 2, plan P11).
public struct MovieFacts: Hashable, Sendable {
    /// Seconds.
    public var duration: Double
    /// The first video track's natural size, pixels.
    public var naturalSize: Size2D
    /// The first video track's nominal frame rate; nil or 0 when unknown (30 is used).
    public var frameRate: Double?

    public init(duration: Double, naturalSize: Size2D, frameRate: Double?) {
        self.duration = duration
        self.naturalSize = naturalSize
        self.frameRate = frameRate
    }
}

public enum MovieLoadError: Error, Hashable, Sendable {
    /// Missing, unreadable or damaged.
    case unreadable
    case noVideoTrack
    /// Not ready within the opening's limit (10 s).
    case timedOut
}

/// Loads a movie's facts; `AssetMovieInfo` (AVFoundation) on macOS. Slow: never on the main actor.
public protocol MovieInfo: Sendable {
    func load(_ movie: URL) async throws(MovieLoadError) -> MovieFacts
}
