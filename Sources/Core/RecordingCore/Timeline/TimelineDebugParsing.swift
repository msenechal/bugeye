import BugeyeCore
import Foundation

/// The portable half of the debug commands (§5.8, L27): argument parsing and `timeline.state`'s JSON. The commands
/// themselves are registered by `DebugTimelineCommands.swift` in debug builds only.
public enum TimelineDebugParsing {
    /// `timeline.set <file name> <RecordingEdit JSON>`: the file name is everything before the first ` {`.
    public static func set(_ argument: String) -> (fileName: String, json: String)? {
        guard let split = argument.range(of: " {") else { return nil }
        let name = String(argument[..<split.lowerBound])
        guard !name.isEmpty else { return nil }
        return (name, String(argument[argument.index(after: split.lowerBound)...]))
    }

    /// `timeline.export <file name> <mode>`: the mode is the last word, one of `mp4-off | mp4-burn | mp4-srt |
    /// gif-<480|720|original>-<10|15|24>[-captions]`.
    public static func export(_ argument: String) -> (fileName: String, choices: ExportChoices)? {
        guard let space = argument.lastIndex(of: " ") else { return nil }
        let name = String(argument[..<space])
        guard !name.isEmpty, let choices = mode(String(argument[argument.index(after: space)...])) else { return nil }
        return (name, choices)
    }

    public static func mode(_ word: String) -> ExportChoices? {
        switch word {
        case "mp4-off": return ExportChoices(format: .mp4, captionExport: .off)
        case "mp4-burn": return ExportChoices(format: .mp4, captionExport: .burnedIn)
        case "mp4-srt": return ExportChoices(format: .mp4, captionExport: .sidecar)
        default: break
        }
        var parts = word.split(separator: "-").map(String.init)
        guard parts.first == "gif" else { return nil }
        parts.removeFirst()
        let captions = parts.last == "captions"
        if captions { parts.removeLast() }
        guard parts.count == 2, let fps = Int(parts[1]), TimelineSettings.fpsChoices.contains(fps) else { return nil }
        let width: GifWidth
        switch parts[0] {
        case "480": width = .w480
        case "720": width = .w720
        case "original": width = .original
        default: return nil
        }
        return ExportChoices(format: .gif, gifWidth: width, gifFps: fps, gifCaptions: captions)
    }
}

/// One entry of `timeline.state` (§5.8).
public struct TimelineDebugState: Hashable, Sendable {
    public var file: String
    public var trim: [Double]
    public var zooms: Int
    public var automaticZooms: Int
    public var captions: Int
    public var origin: String
    public var notice: String?
    public var preparing: Bool
    public var exporting: Double?
    public var saveFailed: Bool

    @MainActor
    public init(_ session: TimelineSession) {
        file = session.fileName
        trim = [session.document.trim.start, session.document.trim.end]
        zooms = session.document.zoom.count
        automaticZooms = session.document.zoom.filter(\.isAutomatic).count
        captions = session.document.captions.count
        origin = session.document.captionOrigin.rawValue
        notice = session.captionsLine
        preparing = session.isPreparing
        exporting = session.exportProgress
        saveFailed = session.saveFailed
    }

    /// The JSON object, keys sorted, `null` for a missing notice or export.
    public var json: [String: Any] {
        [
            "file": file, "trim": trim, "zooms": zooms, "automaticZooms": automaticZooms, "captions": captions,
            "origin": origin, "notice": notice ?? NSNull(), "preparing": preparing,
            "exporting": exporting ?? NSNull(), "saveFailed": saveFailed,
        ]
    }

    /// `[{…}, …]` for the open windows, then `{"file":…,"error":…}` for each load failure.
    @MainActor
    public static func text(_ sessions: TimelineSessions) -> String {
        var objects: [[String: Any]] = sessions.openSessions.map { TimelineDebugState($0).json }
        for (file, reason) in sessions.loadFailures.sorted(by: { $0.key < $1.key }) {
            objects.append(["file": file, "error": reason])
        }
        guard let data = try? JSONSerialization.data(withJSONObject: objects, options: [.sortedKeys]) else {
            return "[]"
        }
        return String(decoding: data, as: UTF8.self)
    }
}
