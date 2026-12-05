import BugeyeCore
import Foundation
import Synchronization

/// What opening a recording reads (§5.1 steps 2–4), shared by the window and Quick Access `Export GIF…` (§5.9).
public struct LoadedRecording: Sendable {
    public var duration: Double
    public var geometry: VideoGeometry
    public var timeline: TimelineFile?
    /// The stored document, normalised; nil without one.
    public var stored: RecordingEdit?
    public var transcript: SpeechTranscript?
    /// The automatic plan for the whole source; empty without a timeline.
    public var plan: [ZoomSegment]

    /// The stored document, else a new one with the automatic plan (§5.1 step 4).
    public func document(for id: CaptureID) -> RecordingEdit {
        if let stored { return stored }
        var edit = RecordingEdit(capture: id, duration: duration, geometry: geometry)
        edit.zoom = plan
        return edit.normalized()
    }
}

/// Why a recording couldn't be opened, for `timeline.state` and the log.
public struct RecordingLoadFailure: Error, Hashable, Sendable {
    public var reason: String
    public init(reason: String) { self.reason = reason }
}

enum RecordingLoader {
    /// Off the main actor: the movie's facts within `timeout`, the timeline (any failure → none), the stored document
    /// and transcript (unknown version or unreadable → none), the geometry and the plan.
    static func load(
        _ item: CaptureItem, movieInfo: any MovieInfo, store: EditStore, motion: any MotionEngine, home: String,
        timeout: Duration
    ) async -> Result<LoadedRecording, RecordingLoadFailure> {
        let movie = item.fileURL
        let facts: MovieFacts
        switch await withTimeout(
            timeout,
            { () async throws(MovieLoadError) -> MovieFacts in
                try await movieInfo.load(movie)
            })
        {
        case .success(let value): facts = value
        case .failure(let error): return .failure(RecordingLoadFailure(reason: "\(error)"))
        }
        guard facts.naturalSize.width > 0, facts.naturalSize.height > 0 else {
            return .failure(RecordingLoadFailure(reason: "noVideoTrack"))
        }
        let timelineURL = EventTimeline.url(for: item.id, home: home)
        let timeline = await Task.detached { () -> TimelineFile? in
            guard let data = try? Data(contentsOf: timelineURL) else { return nil }
            return try? TimelineReader.read(data)
        }.value
        let stored = await store.loadEdit(item.id)
        let transcript = await store.loadTranscript(item.id)

        let pixelSize = facts.naturalSize
        let pointSize: Size2D
        if let area = timeline?.header.target.area.size, area.width > 0, area.height > 0 {
            pointSize = area
        } else {
            let scale = item.pixelsPerPoint > 0 ? item.pixelsPerPoint : 1
            pointSize = Size2D(width: pixelSize.width / scale, height: pixelSize.height / scale)
        }
        let rate = facts.frameRate ?? 0
        let geometry = VideoGeometry(pixelSize: pixelSize, pointSize: pointSize, frameRate: rate > 0 ? rate : 30)
        let plan =
            timeline.map { motion.zoomPlan(timeline: $0, geometry: geometry, duration: facts.duration) } ?? []
        return .success(
            LoadedRecording(
                duration: facts.duration, geometry: geometry, timeline: timeline, stored: stored,
                transcript: transcript, plan: plan))
    }

    /// The operation's result, or `.timedOut` if it isn't done within `limit` (the operation is then cancelled, and
    /// not awaited: an adapter that ignores cancellation can't hold the caller).
    static func withTimeout<T: Sendable>(
        _ limit: Duration, _ operation: @escaping @Sendable () async throws(MovieLoadError) -> T
    ) async -> Result<T, MovieLoadError> {
        let once = ResumeOnce<Result<T, MovieLoadError>>()
        return await withCheckedContinuation { continuation in
            once.set(continuation)
            let work = Task {
                do throws(MovieLoadError) {
                    once.resume(.success(try await operation()))
                } catch {
                    once.resume(.failure(error))
                }
            }
            Task {
                try? await Task.sleep(for: limit)
                if once.resume(.failure(.timedOut)) { work.cancel() }
            }
        }
    }
}

/// Resumes a continuation once; later calls return false.
final class ResumeOnce<Value: Sendable>: Sendable {
    private let state = Mutex<(continuation: CheckedContinuation<Value, Never>?, value: Value?, done: Bool)>(
        (nil, nil, false))

    func set(_ continuation: CheckedContinuation<Value, Never>) {
        let early: Value? = state.withLock { state in
            if let value = state.value {
                state.value = nil
                return value
            }
            state.continuation = continuation
            return nil
        }
        if let early { continuation.resume(returning: early) }
    }

    @discardableResult
    func resume(_ value: Value) -> Bool {
        let continuation: CheckedContinuation<Value, Never>?? = state.withLock { state in
            guard !state.done else { return .none }
            state.done = true
            guard let continuation = state.continuation else {
                state.value = value
                return .some(nil)
            }
            state.continuation = nil
            return .some(continuation)
        }
        guard let continuation else { return false }
        continuation?.resume(returning: value)
        return true
    }
}
