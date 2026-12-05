import BugeyeCore

/// Fast pointer motion (spec §5.1 step 1, Z8, plan P3).
public enum FastMotion {
    /// The length of the interpolated pointer path over [t − 0.2, t] (never before the first sample) ÷ 0.2.
    public static func speed(at t: Double, path: PointerPath) -> Double {
        let samples = path.samples
        guard let first = samples.first, t > first.t, let k = path.index(atOrBefore: t) else { return 0 }
        let from = max(t - ZoomRules.fastWindow, first.t)
        let j = path.index(atOrBefore: from) ?? 0
        let start = path.trackedPoint(at: from)
        let end = path.trackedPoint(at: t)
        let length: Double
        if j == k {
            length = distance(start, end)
        } else {
            // from → sample j + 1, the samples up to k, then sample k → t.
            length =
                distance(start, samples[j + 1].point) + path.cumulative[k] - path.cumulative[j + 1]
                + distance(samples[k].point, end)
        }
        return length / ZoomRules.fastWindow
    }

    /// Runs of consecutive samples faster than `ZoomRules.fastSpeed`, as [first t, last t]; runs less than 0.1 s
    /// apart merge.
    public static func intervals(_ path: PointerPath, areaWidth: Double) -> [MediaRange] {
        let threshold = ZoomRules.fastSpeed(areaWidth: areaWidth)
        var runs: [MediaRange] = []
        var current: MediaRange?
        let samples = path.samples
        var j = 0
        for (k, sample) in samples.enumerated() {
            // The same as `speed(at:)`, walking j forward instead of searching for it.
            let from = max(sample.t - ZoomRules.fastWindow, samples[0].t)
            while j + 1 <= k, samples[j + 1].t <= from { j += 1 }
            var speed = 0.0
            if k > 0 {
                let a = samples[j]
                let start: Point2D
                if j + 1 <= k, a.t < from {
                    let b = samples[j + 1]
                    let u = (from - a.t) / (b.t - a.t)
                    start = Point2D(
                        x: a.point.x + (b.point.x - a.point.x) * u, y: a.point.y + (b.point.y - a.point.y) * u)
                } else {
                    start = a.point
                }
                let length =
                    j == k ? 0 : distance(start, samples[j + 1].point) + path.cumulative[k] - path.cumulative[j + 1]
                speed = length / ZoomRules.fastWindow
            }
            if speed > threshold {
                if current == nil { current = MediaRange(start: sample.t, end: sample.t) }
                current?.end = sample.t
            } else if let run = current {
                runs.append(run)
                current = nil
            }
        }
        if let current { runs.append(current) }
        var merged: [MediaRange] = []
        for run in runs {
            if let last = merged.last, run.start - last.end < ZoomRules.fastMerge {
                merged[merged.count - 1].end = run.end
            } else {
                merged.append(run)
            }
        }
        return merged
    }

    static func distance(_ a: Point2D, _ b: Point2D) -> Double {
        let dx = b.x - a.x
        let dy = b.y - a.y
        return (dx * dx + dy * dy).squareRoot()
    }
}
