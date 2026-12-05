import BugeyeCore

/// Fast pointer motion (spec §5.1 step 1, Z8, plan P3).
public enum FastMotion {
    /// The length of the interpolated pointer path over [t − 0.2, t] (never before the first sample) ÷ 0.2.
    public static func speed(at t: Double, path: PointerPath) -> Double {
        let samples = path.samples
        guard let first = samples.first, t > first.t else { return 0 }
        let from = max(t - ZoomRules.fastWindow, first.t)
        var length = 0.0
        var previous = path.trackedPoint(at: from)
        var i = (path.index(atOrBefore: from) ?? 0) + 1
        while i < samples.count, samples[i].t < t {
            length += distance(previous, samples[i].point)
            previous = samples[i].point
            i += 1
        }
        length += distance(previous, path.trackedPoint(at: t))
        return length / ZoomRules.fastWindow
    }

    /// Runs of consecutive samples faster than `ZoomRules.fastSpeed`, as [first t, last t]; runs less than 0.1 s
    /// apart merge.
    public static func intervals(_ path: PointerPath, areaWidth: Double) -> [MediaRange] {
        let threshold = ZoomRules.fastSpeed(areaWidth: areaWidth)
        var runs: [MediaRange] = []
        var current: MediaRange?
        for sample in path.samples {
            if speed(at: sample.t, path: path) > threshold {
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
