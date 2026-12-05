import Foundation

// The export seam (contracts §4.5, N11): the export epic renders (`MediaExporter`), the timeline delivers.

public enum CaptionExport: String, Hashable, Codable, Sendable, CaseIterable { case off, burnedIn, sidecar }

public enum GifWidth: Int, Hashable, Codable, Sendable, CaseIterable {
    case w480 = 480, w720 = 720, original = 0
}

public enum ExportFormat: Hashable, Sendable {
    case mp4(captions: CaptionExport)
    /// fps ∈ {10, 15, 24}.
    case gif(width: GifWidth, fps: Int, burnCaptions: Bool)
}

public struct ExportJob: Sendable {
    public var source: URL
    public var edit: RecordingEdit
    public var format: ExportFormat
    /// An empty folder the exporter writes into; the caller removes it afterwards.
    public var workFolder: URL
    /// File stem for the outputs ("Recording 2026-12-05 at 10.03.12 (edited)").
    public var stem: String
    /// Builds the composer for an output size (the exporter decides the size; the caller fixes the rest).
    public var composer: @Sendable (Size2D) -> any FrameComposing
    /// The .srt text, for `.mp4(captions: .sidecar)` only.
    public var subtitles: String?

    public init(
        source: URL, edit: RecordingEdit, format: ExportFormat, workFolder: URL, stem: String,
        composer: @escaping @Sendable (Size2D) -> any FrameComposing, subtitles: String? = nil
    ) {
        self.source = source
        self.edit = edit
        self.format = format
        self.workFolder = workFolder
        self.stem = stem
        self.composer = composer
        self.subtitles = subtitles
    }
}

public struct ExportOutput: Hashable, Sendable {
    /// <workFolder>/<stem>.mp4 or .gif.
    public var file: URL
    /// <workFolder>/<stem>.srt, for a sidecar export.
    public var sidecar: URL?
    public var duration: Double
    public var pixelSize: Size2D
    /// The first output frame, at most `CaptureEvent.previewMaxWidth` wide; nil if it couldn't be made.
    public var preview: PixelBuffer?

    public init(file: URL, sidecar: URL?, duration: Double, pixelSize: Size2D, preview: PixelBuffer?) {
        self.file = file
        self.sidecar = sidecar
        self.duration = duration
        self.pixelSize = pixelSize
        self.preview = preview
    }
}

/// GIF sizing and timing, pure (design/04 §2.14). Implemented and tested here: the export epic encodes with it and the
/// timeline's sheet shows the size it will give.
public enum GifPlan {
    public static let pixelBudget = 150_000_000

    /// Scaled to the preset width (480 or 720), never up; `original` keeps `source`. Height rounded, at least 1.
    public static func outputSize(source: Size2D, width: GifWidth) -> Size2D {
        let target = Double(width.rawValue)
        guard width != .original, source.width > target else { return source }
        let height = (source.height * target / source.width).rounded()
        return Size2D(width: target, height: max(1, height))
    }

    /// frames = ceil(duration × fps); over `pixelBudget` total pixels, both sides scale by √(budget ÷ total),
    /// rounded down, at least 16 px wide.
    public static func budgetedSize(_ size: Size2D, duration: Double, fps: Int) -> Size2D {
        let frames = (max(0, duration) * Double(max(0, fps))).rounded(.up)
        let total = size.width * size.height * frames
        guard total > Double(pixelBudget) else { return size }
        let scale = (Double(pixelBudget) / total).squareRoot()
        return Size2D(
            width: max(16, (size.width * scale).rounded(.down)), height: max(1, (size.height * scale).rounded(.down)))
    }

    /// 0, 1/fps, … strictly before `duration`.
    public static func frameTimes(duration: Double, fps: Int) -> [Double] {
        guard fps > 0, duration > 0, duration.isFinite else { return [] }
        var times: [Double] = []
        var i = 0
        while true {
            let t = Double(i) / Double(fps)
            guard t < duration else { return times }
            times.append(t)
            i += 1
        }
    }

    /// Centisecond delays spread on the frame rate: delay i = round(100(i+1)/fps) − round(100i/fps), rounding half
    /// away from zero (15 fps: 7, 6, 7, 7, 6, 7, …; 24 fps: 4, 4, 5, 4, 4, 4, …).
    public static func delays(count: Int, fps: Int) -> [Int] {
        guard count > 0, fps > 0 else { return [] }
        // round(100k / fps), half away from zero, in integers: (200k + fps) / (2 fps) for k ≥ 0.
        func centiseconds(_ k: Int) -> Int { (200 * k + fps) / (2 * fps) }
        return (0..<count).map { centiseconds($0 + 1) - centiseconds($0) }
    }
}

/// errorDescription settled here (N19).
public enum ExportError: Error, Hashable, Sendable, LocalizedError {
    /// nil description: never shown
    case cancelled
    /// "The recording couldn't be read."
    case sourceUnreadable
    /// "There isn't enough disk space to export it."
    case notEnoughSpace
    /// "The video couldn't be encoded."
    case encoderFailed
    /// "Exporting took too long and was stopped."
    case timedOut

    public var errorDescription: String? {
        switch self {
        case .cancelled: nil
        case .sourceUnreadable: "The recording couldn't be read."
        case .notEnoughSpace: "There isn't enough disk space to export it."
        case .encoderFailed: "The video couldn't be encoded."
        case .timedOut: "Exporting took too long and was stopped."
        }
    }
}

/// Renders one export (N11). Slow: never on the main actor. Cancelling the task stops it, removes partial files
/// and throws `.cancelled`. `progress` goes from 0 to 1, at most 10 times a second.
public protocol MediaExporting: Sendable {
    func export(_ job: ExportJob, progress: @escaping @Sendable (Double) -> Void) async throws(ExportError)
        -> ExportOutput
}
