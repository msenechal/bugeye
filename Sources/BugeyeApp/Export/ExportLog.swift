import BugeyeCore
import Foundation
import os

/// The export's log lines (export §5.5), category `export`. Never logs paths beyond file names, or caption text.
enum ExportLog {
    static let logger = Logger(subsystem: CaptureFolders.bundleID, category: "export")

    /// "export <mp4|gif> <w>x<h> <seconds> s captions=<off|burnedIn|sidecar>"
    static func startLine(_ format: ExportFormat, size: Size2D, seconds: Double) -> String {
        let kind: String
        let captions: CaptionExport
        switch format {
        case .mp4(let mode):
            kind = "mp4"
            captions = mode
        case .gif(_, _, let burn):
            kind = "gif"
            captions = burn ? .burnedIn : .off
        }
        let width = Int(size.width.rounded())
        let height = Int(size.height.rounded())
        return "export \(kind) \(width)x\(height) \(String(format: "%.1f", seconds)) s captions=\(captions.rawValue)"
    }

    /// "exported in <ms> ms (<x.x>× realtime)"
    static func doneLine(elapsed: Duration, outputSeconds: Double) -> String {
        let seconds = Double(elapsed.components.seconds) + Double(elapsed.components.attoseconds) / 1e18
        let speed = seconds > 0 ? outputSeconds / seconds : 0
        return "exported in \(milliseconds(elapsed)) ms (\(String(format: "%.1f", speed))× realtime)"
    }

    /// "failed: <error>"
    static func failedLine(_ error: ExportError) -> String { "failed: \(error)" }

    static func milliseconds(_ duration: Duration) -> Int {
        Int(duration.components.seconds * 1000 + duration.components.attoseconds / 1_000_000_000_000_000)
    }

    static func started(_ format: ExportFormat, size: Size2D, seconds: Double) {
        logger.info("\(startLine(format, size: size, seconds: seconds), privacy: .public)")
    }

    static func done(elapsed: Duration, outputSeconds: Double) {
        logger.info("\(doneLine(elapsed: elapsed, outputSeconds: outputSeconds), privacy: .public)")
    }

    static func failed(_ error: ExportError) {
        logger.error("\(failedLine(error), privacy: .public)")
    }

    static func cancelled() {
        logger.info("cancelled")
    }

    /// "preview frame <ms> ms", debug builds only, every 300th composed frame.
    static func previewFrame(number: Int, elapsed: Duration) {
        #if DEBUG
            guard number % 300 == 0 else { return }
            logger.debug("preview frame \(milliseconds(elapsed), privacy: .public) ms")
        #endif
    }
}
