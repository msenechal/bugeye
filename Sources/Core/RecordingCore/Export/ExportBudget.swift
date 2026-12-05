import BugeyeCore
import Foundation

/// The export's portable rules (export spec X5, X7): disk estimates, the deadline and the preview's render size.
/// Decimal units, as `DiskGuard` and Finder count them.
public enum ExportBudget {
    /// Every estimate adds 100 MB of headroom (X7).
    public static let marginBytes: Int64 = 100_000_000
    /// The shortest deadline, seconds (X7).
    public static let minimumDeadline: Double = 120
    /// The longest deadline, seconds: a year, so a broken huge duration never overflows a clock instant.
    public static let maximumDeadline: Double = 365 * 86_400

    /// MP4: `2 × source bytes × (trim ÷ duration) + 100 MB`. The share is clamped into [0, 1]; an unknown or
    /// broken duration or trim counts the whole source.
    public static func mp4Bytes(sourceBytes: Int64, trim: Double, duration: Double) -> Int64 {
        let share: Double
        if duration.isFinite, duration > 0, trim.isFinite {
            share = min(max(trim / duration, 0), 1)
        } else {
            share = 1
        }
        let source = Double(max(sourceBytes, 0))
        return saturatingSum(marginBytes, 2 * source * share)
    }

    /// GIF: `0.3 × width × height × frames + 100 MB`; broken sizes (a side not above 0) count nothing.
    public static func gifBytes(size: Size2D, frames: Int) -> Int64 {
        guard size.width > 0, size.height > 0 else { return marginBytes }
        let pixels = size.width * size.height * Double(max(frames, 0))
        guard pixels.isFinite, pixels > 0 else { return marginBytes }
        return saturatingSum(marginBytes, 0.3 * pixels)
    }

    /// `base + bytes` rounded up, `Int64.max` when it doesn't fit (claude-review on #36).
    static func saturatingSum(_ base: Int64, _ bytes: Double) -> Int64 {
        let total = Double(base) + bytes.rounded(.up)
        // Int64.max isn't exact as a Double: anything at or above 2^63 saturates.
        guard total < 9_223_372_036_854_775_808.0 else { return .max }
        return Int64(total)
    }

    /// Enough when `free ≥ needed`. Unknown free space (the volume couldn't be asked) doesn't block an export.
    public static func hasSpace(needed: Int64, free: Int64?) -> Bool {
        guard let free else { return true }
        return free >= needed
    }

    /// Seconds: `max(120, 4 × output duration)`, at most `maximumDeadline`; a broken duration gets the minimum.
    public static func deadline(outputDuration: Double) -> Double {
        guard outputDuration.isFinite else { return minimumDeadline }
        return min(maximumDeadline, max(minimumDeadline, 4 * outputDuration))
    }

    /// The preview's render size (X5, `PreviewComposition.renderSize`): `viewPixels` fitted to the source's aspect,
    /// never larger than `source`, both sides even (rounded down) and at least 2 — except a source side under 2
    /// pixels, which is kept. An empty or broken view gets 2 × 2 (the window rebuilds once it has a size); an empty
    /// source gets `.zero`.
    public static func previewSize(viewPixels: Size2D, source: Size2D) -> Size2D {
        guard source.width.isFinite, source.height.isFinite, source.width > 0, source.height > 0 else { return .zero }
        let smallest = Size2D(width: min(2, source.width), height: min(2, source.height))
        guard viewPixels.width.isFinite, viewPixels.height.isFinite, viewPixels.width > 0, viewPixels.height > 0
        else { return smallest }
        let scale = min(viewPixels.width / source.width, viewPixels.height / source.height, 1)
        func even(_ value: Double, cap: Double) -> Double { min(cap, max(2, (value / 2).rounded(.down) * 2)) }
        return Size2D(
            width: even(source.width * scale, cap: source.width),
            height: even(source.height * scale, cap: source.height))
    }
}
