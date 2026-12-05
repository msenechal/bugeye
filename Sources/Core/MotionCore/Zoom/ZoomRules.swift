import BugeyeCore

/// Every zoom constant (spec §5.1, Z3). Tuning after the manual pass changes these values only.
public enum ZoomRules {
    /// E: the longest ease in or out, seconds (Z5).
    public static let ease = 0.7
    /// How long before the first click a zoom finishes easing in, seconds.
    public static let lead = 0.3
    /// How long a zoom holds after its last activity, seconds.
    public static let hold = 1.5
    /// The shortest hold between the ease in and the ease out, seconds.
    public static let minimumHold = 1.0
    /// Clicks further apart than this start a new cluster, seconds.
    public static let clusterGap = 2.5
    /// Segments this close or closer are joined by a pan, seconds (Z6).
    public static let panGap = 3.0
    /// Time with the pointer outside the viewport that makes a segment follow it, seconds.
    public static let followOutside = 0.5
    /// The following camera's time constant, seconds.
    public static let followTimeConstant = 0.3
    /// Half the side of the square around a click, points.
    public static let clickPad = 60.0
    /// The zoom box is fitted with this margin.
    public static let fitMargin = 1.2
    /// An element frame counts only when at most this fraction of the area's width and height (Z9).
    public static let elementMaxFraction = 0.5
    /// The window over which pointer speed is measured, seconds (Z8).
    public static let fastWindow = 0.2
    /// Fast intervals closer than this merge, seconds.
    public static let fastMerge = 0.1
    /// The following dead zone, as a fraction of the viewport on each side of its centre.
    public static let followDeadZone = 0.3
    /// Camera and following samples a second (Z7).
    public static let sampleRate = 60.0
    /// A break or a fast flick never cuts a hold earlier than this after the last click, seconds.
    public static let breakHoldFloor = 0.3
    /// The length Add Zoom inserts, seconds (§5.4).
    public static let addZoomLength = 3.0

    /// The smallest zoom an automatic segment may have: the first of `geometry.zoomChoices`.
    public static func minimumScale(_ geometry: VideoGeometry) -> Double { geometry.zoomChoices.first ?? 1 }

    /// max(1000, 0.75 × W) points a second (Z8).
    public static func fastSpeed(areaWidth: Double) -> Double { max(1000, 0.75 * areaWidth) }

    /// easeInOutCubic, `x` clamped to [0, 1] (Z5).
    public static func ease(_ x: Double) -> Double {
        let x = min(max(x, 0), 1)
        if x < 0.5 { return 4 * x * x * x }
        let y = -2 * x + 2
        return 1 - y * y * y / 2
    }

    /// E_k = min(E, duration ÷ 2.5).
    public static func ease(forDuration duration: Double) -> Double { min(ease, max(0, duration) / 2.5) }
}
