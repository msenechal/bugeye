import AVFoundation
import BugeyeCore
import RecordingCore

/// `MovieInfo` on AVFoundation (§5.1 step 2): the duration, and the first video track's natural size (after its
/// preferred transform) and nominal frame rate.
struct AssetMovieInfo: MovieInfo {
    func load(_ movie: URL) async throws(MovieLoadError) -> MovieFacts {
        guard FileManager.default.isReadableFile(atPath: movie.path) else { throw .unreadable }
        let asset = AVURLAsset(url: movie)
        let duration: CMTime
        let tracks: [AVAssetTrack]
        do {
            duration = try await asset.load(.duration)
            tracks = try await asset.loadTracks(withMediaType: .video)
        } catch {
            throw .unreadable
        }
        if Task.isCancelled { throw .timedOut }
        guard let track = tracks.first else { throw .noVideoTrack }
        let size: CGSize
        let transform: CGAffineTransform
        let rate: Float
        do {
            (size, transform, rate) = try await track.load(.naturalSize, .preferredTransform, .nominalFrameRate)
        } catch {
            throw .unreadable
        }
        let oriented = size.applying(transform)
        let seconds = duration.seconds
        guard seconds.isFinite, seconds > 0 else { throw .unreadable }
        return MovieFacts(
            duration: seconds, naturalSize: Size2D(width: abs(oriented.width), height: abs(oriented.height)),
            frameRate: rate > 0 ? Double(rate) : nil)
    }
}
