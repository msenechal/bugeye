import AVFoundation
import AppKit
import BugeyeCore

/// The filmstrip's frames (§5.2): made off the main actor by `AVAssetImageGenerator`, cached by time (to the tenth
/// of a second) at a fixed thumbnail height.
@MainActor
final class FilmstripLoader {
    private let generator: AVAssetImageGenerator
    private var cache: [Int: CGImage] = [:]
    private var requested: Set<Int> = []
    /// Called on the main actor when a frame arrives.
    var onFrame: (@MainActor () -> Void)?

    init(movie: URL, height: CGFloat) {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: movie))
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: height * 4, height: height)
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.5, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.5, preferredTimescale: 600)
        self.generator = generator
    }

    private static func key(_ t: Double) -> Int { Int((t * 10).rounded()) }

    /// The cached frame for `t`, or nil (and a request for it).
    func frame(at t: Double) -> CGImage? {
        let key = Self.key(t)
        if let image = cache[key] { return image }
        guard !requested.contains(key) else { return nil }
        requested.insert(key)
        let generator = generator
        let time = CMTime(seconds: t, preferredTimescale: 600)
        Task { [weak self] in
            let image = try? await generator.image(at: time).image
            guard let self, let image else { return }
            self.cache[key] = image
            self.onFrame?()
        }
        return nil
    }

    func cancel() {
        generator.cancelAllCGImageGeneration()
    }
}
