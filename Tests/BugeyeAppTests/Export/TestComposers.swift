import BugeyeCore
import Foundation
import Synchronization

/// Composers for the export's tests (export §7). Each draws the source frame through `FrameImage.id`, as motion's
/// composer does (contracts N8).

/// The frame over the whole output, except 2× on the top-left quadrant from 1 s to before 2 s.
struct ZoomTopLeftComposer: FrameComposing {
    let outputSize: Size2D

    func displayList(at t: Double) -> DisplayList {
        let scale = (1..<2).contains(t) ? 2.0 : 1.0
        let rect = Rect2D(x: 0, y: 0, width: outputSize.width * scale, height: outputSize.height * scale)
        let bounds = VectorPath.rect(Rect2D(x: 0, y: 0, width: outputSize.width, height: outputSize.height))
        return DisplayList(
            size: outputSize,
            commands: [.pushGroup(GroupStyle()), .clip(bounds), .image(imageID: FrameImage.id, rect: rect), .popGroup])
    }
}

/// One colour over the whole output; the frame isn't drawn.
struct SolidComposer: FrameComposing {
    let outputSize: Size2D
    let color: RGBAColor

    func displayList(at t: Double) -> DisplayList {
        DisplayList(
            size: outputSize,
            commands: [
                .fillPath(
                    .rect(Rect2D(x: 0, y: 0, width: outputSize.width, height: outputSize.height)), color: color)
            ])
    }
}

/// `ZoomTopLeftComposer`'s frame with a burned-in two-line caption band of text runs, sized to the output height
/// (the X6 export bar's stand-in for motion's captions, plan P7).
struct CaptionBandComposer: FrameComposing {
    let outputSize: Size2D

    func displayList(at t: Double) -> DisplayList {
        var list = ZoomTopLeftComposer(outputSize: outputSize).displayList(at: t)
        let fontSize = max(12, outputSize.height * 0.045)
        let bandHeight = fontSize * 3
        let band = Rect2D(
            x: outputSize.width * 0.1, y: outputSize.height - bandHeight - fontSize, width: outputSize.width * 0.8,
            height: bandHeight)
        let font = FontDescriptor(name: ".AppleSystemUIFont", size: fontSize, weight: 0.3)
        let white = RGBAColor(red: 1, green: 1, blue: 1)
        list.commands += [
            .fillPath(.rect(band), color: RGBAColor(red: 0, green: 0, blue: 0, alpha: 0.6)),
            .textRun(
                "Choose Export… in Keynote, then pick",
                origin: Point2D(x: band.minX + fontSize, y: band.minY + fontSize * 1.2),
                font: font, color: white),
            .textRun(
                "the MP4 format and press Save (\(Int(t)) s)",
                origin: Point2D(x: band.minX + fontSize, y: band.minY + fontSize * 2.4), font: font, color: white),
        ]
        return list
    }
}

/// Wraps a composer and counts the frames asked.
final class CountingComposer: FrameComposing {
    let inner: any FrameComposing
    private let count = Mutex(0)

    init(_ inner: any FrameComposing) { self.inner = inner }

    var outputSize: Size2D { inner.outputSize }
    var frames: Int { count.withLock { $0 } }

    func displayList(at t: Double) -> DisplayList {
        count.withLock { $0 += 1 }
        return inner.displayList(at: t)
    }
}
