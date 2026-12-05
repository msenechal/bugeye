import BugeyeCore
import Foundation

/// The `.srt` for the trimmed output (spec §5.8, Z14): UTF-8 without BOM, LF line ends, times relative to the trim.
public enum SubtitleWriter {
    public static func subtitles(_ edit: RecordingEdit) -> String {
        let edit = edit.normalized()
        let trim = edit.trim
        var blocks: [String] = []
        for cue in edit.captions where !cue.text.isEmpty {
            let start = max(cue.range.start, trim.start)
            let end = min(cue.range.end, trim.end)
            guard end - start >= CaptionRules.subtitleMinimum - 1e-9 else { continue }
            let lines = CaptionLineBreaker.lines(cue.text).joined(separator: "\n")
            blocks.append(
                "\(blocks.count + 1)\n\(timestamp(start - trim.start)) --> \(timestamp(end - trim.start))\n\(lines)")
        }
        return blocks.isEmpty ? "" : blocks.joined(separator: "\n\n") + "\n"
    }

    /// HH:MM:SS,mmm, milliseconds rounded half up (plan P12).
    public static func timestamp(_ seconds: Double) -> String {
        let total = Int((max(0, seconds) * 1000 + 0.5 + 1e-9).rounded(.down))
        let ms = total % 1000
        let s = total / 1000 % 60
        let m = total / 60_000 % 60
        let h = total / 3_600_000
        return String(format: "%02d:%02d:%02d,%03d", h, m, s, ms)
    }
}
