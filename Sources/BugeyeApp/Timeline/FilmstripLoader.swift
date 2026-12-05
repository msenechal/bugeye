import AVFoundation
import AppKit
import BugeyeCore

/// The filmstrip's frames (§5.2): made off the main actor by `AVAssetImageGenerator`, cached by time (to the tenth
/// of a second) at the lane's height.
@MainActor
final class FilmstripLoader {
    private let movie: URL
    private let height: CGFloat
    private var cache: [Int: CGImage] = [:]
    private var requested: Set<Int> = []
    private var cancelled = false
    /// Called on the main actor when a frame arrives.
    var onFrame: (@MainActor () -> Void)?

    init(movie: URL, height: CGFloat) {
        self.movie = movie
        self.height = height
    }

    private static func key(_ t: Double) -> Int { Int((t * 10).rounded()) }

    /// The cached frame for `t`, or nil (and a request for it).
    func frame(at t: Double) -> CGImage? {
        let key = Self.key(t)
        if let image = cache[key] { return image }
        guard !cancelled, !requested.contains(key) else { return nil }
        requested.insert(key)
        let movie = movie
        let height = height
        Task { [weak self] in
            let image = await Self.image(movie: movie, at: t, height: height)
            guard let self, !self.cancelled, let image else { return }
            self.cache[key] = image
            self.onFrame?()
        }
        return nil
    }

    func cancel() {
        cancelled = true
    }

    /// One frame, off the main actor; nil when it couldn't be made.
    nonisolated private static func image(movie: URL, at t: Double, height: CGFloat) async -> CGImage? {
        await Task.detached {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: movie))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: height * 4, height: height)
            generator.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
            generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)
            return try? await generator.image(at: CMTime(seconds: t, preferredTimescale: 600)).image
        }.value
    }
}
