/// The timeline window's clock text (spec §5.2, plan P8): `m:ss.t`, `h:mm:ss.t` from an hour, truncated to tenths.
public enum TimelineTime {
    /// "0:12.4", "1:30.0", "1:00:00.0". Anything that isn't a finite, non-negative number reads "0:00.0".
    public static func text(seconds: Double) -> String {
        let tenths = wholeTenths(seconds)
        return clock(tenths / 10) + ".\(tenths % 10)"
    }

    /// The ruler's labels, without tenths: "0:12", "1:00:00".
    public static func rulerText(seconds: Double) -> String {
        clock(wholeTenths(seconds) / 10)
    }

    /// The inspector's range: "0:12.4 – 0:16.0".
    public static func rangeText(start: Double, end: Double) -> String {
        text(seconds: start) + " – " + text(seconds: end)
    }

    /// Whole tenths, truncated. A tenth of a microsecond of slack keeps 2.3 (22.999… tenths in `Double`) at 23. Capped at 10⁹ s so
    /// a huge value can't trap the conversion.
    private static func wholeTenths(_ seconds: Double) -> Int {
        guard seconds.isFinite, seconds > 0 else { return 0 }
        return Int((min(seconds, 1e9) * 10 + 1e-6).rounded(.down))
    }

    private static func clock(_ whole: Int) -> String {
        let hours = whole / 3600
        let minutes = whole % 3600 / 60
        let secs = whole % 60
        if hours > 0 { return "\(hours):\(two(minutes)):\(two(secs))" }
        return "\(minutes):\(two(secs))"
    }

    private static func two(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
}
