import BugeyeCore

/// The yellow frame of L10: where a zoom segment's view lies in the source, and the mapping between the preview's
/// aspect-fit video rect and recorded points.
public enum ZoomFrameGeometry {
    /// The part of the area a segment shows: the area ÷ scale, centred on the focus, kept inside the area (points).
    public static func viewRect(of segment: ZoomSegment, area: Size2D) -> Rect2D {
        let scale = segment.scale > 0 && segment.scale.isFinite ? segment.scale : 1
        let width = area.width / scale
        let height = area.height / scale
        let x = min(max(segment.focus.x - width / 2, 0), max(0, area.width - width))
        let y = min(max(segment.focus.y - height / 2, 0), max(0, area.height - height))
        return Rect2D(x: x, y: y, width: width, height: height)
    }

    /// The focus that puts the view's centre at `center` (points), clamped into the area.
    public static func focus(center: Point2D, area: Size2D) -> Point2D {
        Point2D(x: min(max(center.x, 0), area.width), y: min(max(center.y, 0), area.height))
    }

    /// `content` aspect-fit and centred in `bounds`.
    public static func aspectFit(_ content: Size2D, in bounds: Rect2D) -> Rect2D {
        guard content.width > 0, content.height > 0, bounds.size.width > 0, bounds.size.height > 0 else {
            return Rect2D(x: bounds.origin.x, y: bounds.origin.y, width: 0, height: 0)
        }
        let scale = min(bounds.size.width / content.width, bounds.size.height / content.height)
        let size = Size2D(width: content.width * scale, height: content.height * scale)
        return Rect2D(
            x: bounds.origin.x + (bounds.size.width - size.width) / 2,
            y: bounds.origin.y + (bounds.size.height - size.height) / 2, width: size.width, height: size.height)
    }
}
