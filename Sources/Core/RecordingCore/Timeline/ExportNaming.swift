import BugeyeCore
import Foundation

/// Export file stems (spec L5): MP4 `<source stem> (edited)`, once; GIF `<source stem>`. The writer adds ` (2)` on a
/// clash.
public enum ExportNaming {
    public static let editedSuffix = " (edited)"

    public static func stem(for source: URL, format: ExportFormat) -> String {
        let stem = source.deletingPathExtension().lastPathComponent
        switch format {
        case .mp4: return stem.hasSuffix(editedSuffix) ? stem : stem + editedSuffix
        case .gif: return stem
        }
    }
}
