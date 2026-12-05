import BugeyeCore

/// Burned-in captions (spec §5.6, Z12, Z19): drawn in output pixels, never zoomed.
public enum CaptionStyle {
    /// Font size as a fraction of the caption scale height, clamped to [14, 72] px at that height.
    public static let sizeFraction = 0.045
    public static let minimumSize = 14.0
    public static let maximumSize = 72.0
    /// A caption that must shrink stops at this size, px at the caption scale height.
    public static let shrinkFloor = 10.0
    /// Semibold (`FontDescriptor.weight`).
    public static let weight = 0.3
    /// Lines wider than this fraction of the output width shrink the cue's font.
    public static let maxWidthFraction = 0.9
    /// The last line's box bottom, as a fraction of the output height.
    public static let bottom = 0.94
    /// Line pitch, × font size.
    public static let linePitch = 1.3
    /// Horizontal padding each side, × font size.
    public static let horizontalPadding = 0.3
    /// Vertical padding above the ascent and below the descent, × font size.
    public static let verticalPadding = 0.12
    /// Box corner radius, × font size.
    public static let cornerRadius = 0.2
    public static let boxColor = RGBAColor(red: 0, green: 0, blue: 0, alpha: 0.75)
    public static let textColor = RGBAColor(red: 1, green: 1, blue: 1, alpha: 1)
    /// Fade in and out, seconds.
    public static let fade = 0.15
    /// Shrink-and-measure passes for a too-wide cue (plan P13).
    static let shrinkPasses = 4

    /// clamp(round(S × 0.045), 14, 72) × Oh ÷ S, S = `scaleHeight ?? Oh` (Z19).
    public static func fontSize(outputHeight: Double, scaleHeight: Double?) -> Double {
        let s = scale(outputHeight: outputHeight, scaleHeight: scaleHeight)
        return min(max((s * sizeFraction).rounded(), minimumSize), maximumSize) * outputHeight / s
    }

    /// 10 × Oh ÷ S.
    public static func minimumFontSize(outputHeight: Double, scaleHeight: Double?) -> Double {
        shrinkFloor * outputHeight / scale(outputHeight: outputHeight, scaleHeight: scaleHeight)
    }

    static func scale(outputHeight: Double, scaleHeight: Double?) -> Double {
        // Below one pixel is a caller's mistake (it would give an enormous font): use the output height.
        if let s = scaleHeight, s.isFinite, s >= 1 { return s }
        return outputHeight > 0 ? outputHeight : 1
    }

    /// One cue laid out: its lines measured at its font.
    public struct Layout: Hashable, Sendable {
        public var range: MediaRange
        public var font: FontDescriptor
        public var lines: [String]
        public var metrics: [TextLineMetrics]
    }

    /// Lines broken (§5.5) and measured; a line wider than 0.9 × Ow shrinks the cue's font (plan P13).
    public static func layout(
        _ cue: CaptionCue, outputSize: Size2D, scaleHeight: Double?, measurer: any TextMeasuring
    ) -> Layout {
        let lines = CaptionLineBreaker.lines(cue.text)
        let floor = minimumFontSize(outputHeight: outputSize.height, scaleHeight: scaleHeight)
        var size = fontSize(outputHeight: outputSize.height, scaleHeight: scaleHeight)
        func measure(_ size: Double) -> [TextLineMetrics] {
            let font = FontDescriptor(name: FontDescriptor.systemFontName, size: size, weight: weight)
            return lines.map { measurer.measure($0, font: font) }
        }
        var metrics = measure(size)
        let limit = maxWidthFraction * outputSize.width
        for _ in 0..<shrinkPasses {
            let widest = metrics.map(\.width).max() ?? 0
            guard widest > limit, size > floor, widest > 0 else { break }
            size = max(size * limit / widest, floor)
            metrics = measure(size)
        }
        return Layout(
            range: cue.range, font: FontDescriptor(name: FontDescriptor.systemFontName, size: size, weight: weight),
            lines: lines, metrics: metrics)
    }

    /// The caption at `t`: a group with the fade's opacity holding each line's box and text, top line first.
    public static func commands(_ layout: Layout, at t: Double, outputSize: Size2D) -> [DisplayCommand] {
        let f = layout.font.size
        let opacity = min(1, (t - layout.range.start) / fade, (layout.range.end - t) / fade)
        var commands: [DisplayCommand] = [.pushGroup(GroupStyle(opacity: max(0, opacity)))]
        // Baselines bottom-up: the last line's box bottom sits at 0.94 × Oh.
        var baselines = [Double](repeating: 0, count: layout.lines.count)
        for i in layout.lines.indices.reversed() {
            if i == layout.lines.count - 1 {
                baselines[i] = outputSize.height * bottom - layout.metrics[i].descent - verticalPadding * f
            } else {
                // 1.3 f, or more when the font's own ascent and descent would make the boxes overlap (final review
                // I1: two 75 % fills over each other draw a darker band).
                let touching = layout.metrics[i].descent + layout.metrics[i + 1].ascent + 2 * verticalPadding * f
                baselines[i] = baselines[i + 1] - max(linePitch * f, touching)
            }
        }
        for (i, line) in layout.lines.enumerated() {
            let m = layout.metrics[i]
            let width = m.width + 2 * horizontalPadding * f
            let top = baselines[i] - m.ascent - verticalPadding * f
            let bottomY = baselines[i] + m.descent + verticalPadding * f
            let box = Rect2D(x: (outputSize.width - width) / 2, y: top, width: width, height: bottomY - top)
            commands.append(.fillPath(.roundedRect(box, cornerRadius: cornerRadius * f), color: boxColor))
            commands.append(
                .textRun(
                    line, origin: Point2D(x: box.minX + horizontalPadding * f, y: baselines[i]), font: layout.font,
                    color: textColor))
        }
        commands.append(.popGroup)
        return commands
    }
}
