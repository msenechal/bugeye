import BugeyeCore
import Foundation
import Testing

/// Golden files under `Fixtures/`. `BUGEYE_RECORD_GOLDENS=1` writes them into the source tree instead of comparing.
enum Goldens {
    static var recording: Bool { ProcessInfo.processInfo.environment["BUGEYE_RECORD_GOLDENS"] == "1" }

    static func sourceURL(_ path: String) -> URL {
        URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().appending(
            path: "Fixtures/\(path)")
    }

    static func write(_ data: Data, _ path: String) throws {
        let url = sourceURL(path)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: url)
    }

    static func read(_ path: String) throws -> Data {
        let file = (path as NSString).lastPathComponent
        let folder = (path as NSString).deletingLastPathComponent
        let url = try #require(
            Bundle.module.url(
                forResource: (file as NSString).deletingPathExtension, withExtension: (file as NSString).pathExtension,
                subdirectory: folder.isEmpty ? "Fixtures" : "Fixtures/\(folder)"), "no golden \(path)")
        return try Data(contentsOf: url)
    }

    static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .prettyPrinted, .withoutEscapingSlashes]
        return encoder
    }
}

/// A zoom segment without its id, for golden plans (spec §6).
struct GoldenSegment: Codable, Hashable {
    var start: Double
    var end: Double
    var scale: Double
    var focusX: Double
    var focusY: Double
    var followsPointer: Bool
    var isAutomatic: Bool

    init(_ s: ZoomSegment) {
        start = s.range.start
        end = s.range.end
        scale = s.scale
        focusX = s.focus.x
        focusY = s.focus.y
        followsPointer = s.followsPointer
        isAutomatic = s.isAutomatic
    }

    func isClose(to other: GoldenSegment) -> Bool {
        abs(start - other.start) < 1e-6 && abs(end - other.end) < 1e-6 && scale == other.scale
            && abs(focusX - other.focusX) < 1e-6 && abs(focusY - other.focusY) < 1e-6
            && followsPointer == other.followsPointer && isAutomatic == other.isAutomatic
    }
}
