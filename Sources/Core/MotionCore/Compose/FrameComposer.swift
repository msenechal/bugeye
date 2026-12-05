import BugeyeCore

/// One output frame as a display list (spec §5.6, N8, Z15). Everything but interpolation is done in `init`.
public struct FrameComposer: FrameComposing {
    public let outputSize: Size2D
    let camera: CameraPath
    let area: Size2D
    let pixelSize: Size2D
    let pixelsPerPoint: Double
    /// The height's own pixel ratio, for y (final review M1; equal to `pixelsPerPoint` when the aspects match).
    let pixelsPerPointY: Double
    /// Burned-in captions, sorted and non-overlapping (`RecordingEdit.normalized()`); empty without burn-in.
    let captions: [CaptionStyle.Layout]

    public init(request: ComposerRequest) {
        let edit = request.edit.normalized()
        outputSize = request.outputSize
        area = edit.geometry.pointSize
        pixelSize = edit.geometry.pixelSize
        pixelsPerPoint = edit.geometry.pixelsPerPoint
        let ratioY =
            edit.geometry.pointSize.height > 0 ? edit.geometry.pixelSize.height / edit.geometry.pointSize.height : 0
        pixelsPerPointY = ratioY.isFinite && ratioY > 0 ? ratioY : edit.geometry.pixelsPerPoint
        let pointer = request.timeline.map { PointerPath(timeline: $0, area: edit.geometry.pointSize) }
        camera = CameraPath(segments: edit.zoom, area: area, duration: edit.duration, pointer: pointer)
        captions =
            request.burnCaptions
            ? edit.captions.filter { !$0.text.isEmpty }.map {
                CaptionStyle.layout(
                    $0, outputSize: request.outputSize, scaleHeight: request.captionScaleHeight,
                    measurer: request.measurer)
            } : []
    }

    public func displayList(at t: Double) -> DisplayList {
        let bounds = Rect2D(x: 0, y: 0, width: outputSize.width, height: outputSize.height)
        var commands: [DisplayCommand] = [
            .pushGroup(GroupStyle(bounds: bounds)), .clip(.rect(bounds)),
            .image(imageID: FrameImage.id, rect: frameRect(at: t)), .popGroup,
        ]
        if let layout = caption(at: t) {
            commands += CaptionStyle.commands(layout, at: t, outputSize: outputSize)
        }
        return DisplayList(size: outputSize, commands: commands)
    }

    /// The source frame under the camera, in output pixels.
    func frameRect(at t: Double) -> Rect2D {
        let whole = Rect2D(x: 0, y: 0, width: outputSize.width, height: outputSize.height)
        guard area.width > 0, area.height > 0 else { return whole }
        let v = camera.camera(at: t).viewport(in: area)
        let vp = Rect2D(
            x: v.minX * pixelsPerPoint, y: v.minY * pixelsPerPointY, width: v.width * pixelsPerPoint,
            height: v.height * pixelsPerPointY)
        guard vp.width > 0 else { return whole }
        let k = outputSize.width / vp.width
        return Rect2D(x: -vp.minX * k, y: -vp.minY * k, width: pixelSize.width * k, height: pixelSize.height * k)
    }

    /// The cue whose range contains `t` (`MediaRange.contains`).
    func caption(at t: Double) -> CaptionStyle.Layout? {
        var low = 0
        var high = captions.count
        while low < high {
            let mid = (low + high) / 2
            if captions[mid].range.start <= t { low = mid + 1 } else { high = mid }
        }
        guard low > 0, captions[low - 1].range.contains(t) else { return nil }
        return captions[low - 1]
    }
}
