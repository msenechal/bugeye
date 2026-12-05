import BugeyeCore
import BugeyeTestSupport
import Foundation
import MotionCore
import Testing

/// Spec §5.6.
@Suite struct FrameComposerTests {
    static func geometry(_ pw: Double, _ ph: Double, _ w: Double, _ h: Double) -> VideoGeometry {
        VideoGeometry(pixelSize: Size2D(width: pw, height: ph), pointSize: Size2D(width: w, height: h), frameRate: 60)
    }

    static let retina = geometry(2560, 1440, 1280, 720)

    static func edit(
        _ geometry: VideoGeometry = retina, zoom: [ZoomSegment] = [], captions: [CaptionCue] = [],
        duration: Double = 20
    ) -> RecordingEdit {
        var edit = RecordingEdit(capture: CaptureID(), duration: duration, geometry: geometry)
        edit.zoom = zoom
        edit.captions = captions
        return edit
    }

    static func composer(
        _ edit: RecordingEdit, output: Size2D, burn: Bool = false, scaleHeight: Double? = nil
    ) -> any FrameComposing {
        FrameComposer(
            request: ComposerRequest(
                edit: edit, timeline: nil, outputSize: output, burnCaptions: burn, measurer: FakeTextMeasurer(),
                captionScaleHeight: scaleHeight))
    }

    static func zoom(_ start: Double, _ end: Double, scale: Double, focus: Point2D) -> ZoomSegment {
        ZoomSegment(range: MediaRange(start: start, end: end), scale: scale, focus: focus, isAutomatic: false)
    }

    static func cue(_ start: Double, _ end: Double, _ text: String) -> CaptionCue {
        CaptionCue(range: MediaRange(start: start, end: end), text: text, kind: .speech)
    }

    static let twoLines = "Now we open the settings and pick a new theme for the editor."

    static func checkGolden(_ list: DisplayList, _ name: String) throws {
        #expect(list.isBalanced)
        let path = "lists/\(name).json"
        if Goldens.recording {
            try Goldens.write(Data((try list.goldenJSON() + "\n").utf8), path)
            return
        }
        let golden = try JSONDecoder().decode(DisplayList.self, from: Goldens.read(path))
        let produced = try list.goldenJSON()
        #expect(golden == list, "golden \(name) differs; produced:\n\(produced)")
    }

    static func frame(_ list: DisplayList) -> Rect2D? {
        for case .image(FrameImage.id, let rect) in list.commands { return rect }
        return nil
    }

    // MARK: The frame

    @Test func theBaseFrameFillsTheOutput() throws {
        let list = Self.composer(Self.edit(), output: Size2D(width: 2560, height: 1440)).displayList(at: 3)
        let bounds = Rect2D(x: 0, y: 0, width: 2560, height: 1440)
        #expect(
            list.commands == [
                .pushGroup(GroupStyle(bounds: bounds)), .clip(.rect(bounds)),
                .image(imageID: FrameImage.id, rect: bounds), .popGroup,
            ])
        #expect(list.size == Size2D(width: 2560, height: 1440))
        try Self.checkGolden(list, "base-2560")
    }

    @Test func aGifSizedBaseFrameIsScaledFromTheSource() {
        let list = Self.composer(Self.edit(), output: Size2D(width: 480, height: 270)).displayList(at: 3)
        #expect(Self.frame(list) == Rect2D(x: 0, y: 0, width: 480, height: 270))
    }

    @Test func midZoomAtACornerTheViewportIsClamped() throws {
        let edit = Self.edit(zoom: [Self.zoom(1, 9, scale: 2, focus: Point2D(x: 0, y: 0))])
        let list = Self.composer(edit, output: Size2D(width: 2560, height: 1440)).displayList(at: 5)
        // viewport (0, 0, 640, 360) pt = (0, 0, 1280, 720) px; k = 2
        #expect(Self.frame(list) == Rect2D(x: 0, y: 0, width: 5120, height: 2880))
        try Self.checkGolden(list, "zoom-2x-corner")
    }

    @Test func midZoomAtTheFarCorner() {
        let edit = Self.edit(zoom: [Self.zoom(1, 9, scale: 2, focus: Point2D(x: 1280, y: 720))])
        let list = Self.composer(edit, output: Size2D(width: 2560, height: 1440)).displayList(at: 5)
        #expect(Self.frame(list) == Rect2D(x: -2560, y: -1440, width: 5120, height: 2880))
    }

    @Test func midEase() throws {
        let edit = Self.edit(zoom: [Self.zoom(1, 9, scale: 2, focus: Point2D(x: 640, y: 360))])
        let list = Self.composer(edit, output: Size2D(width: 2560, height: 1440)).displayList(at: 1.35)
        // ease(0.5) = 0.5: viewport 960 × 540 pt around the centre, k = 2560 / 1920
        let rect = try #require(Self.frame(list))
        #expect(abs(rect.width - 2560 * 4 / 3) < 1e-6)
        #expect(abs(rect.origin.x + 320 * 4 / 3) < 1e-6)  // 160 pt = 320 px from the left
        try Self.checkGolden(list, "zoom-mid-ease")
    }

    // MARK: Captions

    @Test func aTwoLineCaptionAt1080p() throws {
        let edit = Self.edit(Self.geometry(1920, 1080, 1920, 1080), captions: [Self.cue(1, 5, Self.twoLines)])
        let list = Self.composer(edit, output: Size2D(width: 1920, height: 1080), burn: true).displayList(at: 3)
        // f = round(1080 × 0.045) = 49
        let runs = list.commands.compactMap { command -> (String, Point2D, FontDescriptor)? in
            if case .textRun(let s, let origin, let font, _) = command { return (s, origin, font) }
            return nil
        }
        #expect(runs.map(\.0) == ["Now we open the settings and pick", "a new theme for the editor."])
        #expect(runs.allSatisfy { $0.2 == FontDescriptor(name: FontDescriptor.systemFontName, size: 49, weight: 0.3) })
        // Last box bottom at 0.94 × 1080: baseline = 1015.2 − 0.2 f − 0.12 f
        #expect(abs(runs[1].1.y - (1015.2 - 0.32 * 49)) < 1e-9)
        #expect(abs(runs[0].1.y - (runs[1].1.y - 1.3 * 49)) < 1e-9)
        try Self.checkGolden(list, "caption-1080p")
    }

    @Test func aTwoLineCaptionAtGifSize() throws {
        let edit = Self.edit(Self.geometry(1920, 1080, 1920, 1080), captions: [Self.cue(1, 5, Self.twoLines)])
        let list = Self.composer(edit, output: Size2D(width: 480, height: 270), burn: true).displayList(at: 3)
        try Self.checkGolden(list, "caption-gif-480")
        // f = clamp(round(12.15), 14, 72) = 14
        #expect(
            list.commands.contains {
                if case .textRun(_, _, let font, _) = $0 { return font.size == 14 }
                return false
            })
    }

    @Test func aCaptionTooWideShrinks() throws {
        let edit = Self.edit(Self.geometry(600, 1000, 600, 1000), captions: [Self.cue(1, 5, Self.twoLines)])
        let list = Self.composer(edit, output: Size2D(width: 600, height: 1000), burn: true).displayList(at: 3)
        try Self.checkGolden(list, "caption-shrunk")
        for case .fillPath(let path, _) in list.commands {
            let xs = path.elements.compactMap { element -> Double? in
                if case .move(let p) = element { return p.x }
                if case .line(let p) = element { return p.x }
                return nil
            }
            #expect(xs.max()! - xs.min()! <= 600)
        }
        for case .textRun(let line, _, let font, _) in list.commands {
            #expect(0.6 * font.size * Double(line.count) <= 0.9 * 600 + 1e-9)
            #expect(font.size >= 10)
        }
    }

    @Test func aShrunkCaptionNeverGoesBelowTenPixelsAtItsScale() {
        let edit = Self.edit(
            Self.geometry(200, 1000, 200, 1000), captions: [Self.cue(1, 5, String(repeating: "x", count: 40))])
        let list = Self.composer(edit, output: Size2D(width: 200, height: 1000), burn: true).displayList(at: 3)
        for case .textRun(_, _, let font, _) in list.commands { #expect(font.size == 10) }
    }

    @Test func aCaptionFadesInAndOut() throws {
        let edit = Self.edit(captions: [Self.cue(1, 5, "Click Save.")])
        let composer = Self.composer(edit, output: Size2D(width: 2560, height: 1440), burn: true)
        func opacity(_ t: Double) -> Double? {
            for case .pushGroup(let style) in composer.displayList(at: t).commands where style.bounds == nil {
                return style.opacity
            }
            return nil
        }
        #expect(abs(opacity(1.05)! - 1 / 3) < 1e-9)
        #expect(opacity(3) == 1)
        #expect(abs(opacity(4.97)! - 0.2) < 1e-9)
        #expect(opacity(5) == nil)
        #expect(opacity(0.99) == nil)
        try Self.checkGolden(composer.displayList(at: 1.05), "caption-fade-in")
    }

    @Test func aPreviewSizedCaptionIsTheExportsScaledDown() throws {
        let geometry = Self.geometry(5120, 2880, 2560, 1440)
        let edit = Self.edit(geometry, captions: [Self.cue(1, 5, Self.twoLines)])
        let export = Self.composer(edit, output: Size2D(width: 5120, height: 2880), burn: true).displayList(at: 3)
        let preview = Self.composer(edit, output: Size2D(width: 1280, height: 720), burn: true, scaleHeight: 2880)
            .displayList(at: 3)
        try Self.checkGolden(preview, "caption-preview")
        func boxes(_ list: DisplayList) -> [[Point2D]] {
            list.commands.compactMap { command in
                guard case .fillPath(let path, _) = command else { return nil }
                return path.elements.compactMap {
                    if case .move(let p) = $0 { return p }
                    if case .line(let p) = $0 { return p }
                    return nil
                }
            }
        }
        let big = boxes(export)
        let small = boxes(preview)
        #expect(big.count == 2 && small.count == 2)
        for (a, b) in zip(big, small) {
            for (p, q) in zip(a, b) {
                #expect(abs(p.x / 4 - q.x) <= 0.5 && abs(p.y / 4 - q.y) <= 0.5)
            }
        }
    }

    @Test func withoutBurnInOrOutsideACueThereIsNoCaption() {
        let edit = Self.edit(captions: [Self.cue(1, 5, "Click Save."), Self.cue(6, 8, "")])
        let off = Self.composer(edit, output: Size2D(width: 2560, height: 1440)).displayList(at: 3)
        #expect(off.commands.count == 4)
        let on = Self.composer(edit, output: Size2D(width: 2560, height: 1440), burn: true)
        #expect(on.displayList(at: 5.5).commands.count == 4)
        #expect(on.displayList(at: 7).commands.count == 4)
        #expect(on.displayList(at: 3).commands.count == 8)
    }

    @Test func everyListIsBalancedAndSized() {
        let edit = Self.edit(
            zoom: [Self.zoom(1, 9, scale: 2.5, focus: Point2D(x: 100, y: 600))],
            captions: [Self.cue(0.5, 3, Self.twoLines), Self.cue(4, 9, "Okay.")])
        let composer = Self.composer(edit, output: Size2D(width: 1920, height: 1080), burn: true)
        for i in 0...200 {
            let list = composer.displayList(at: Double(i) * 0.1)
            #expect(list.isBalanced)
            #expect(list.size == Size2D(width: 1920, height: 1080))
        }
    }

    @Test func anEmptyAreaDrawsTheWholeFrame() {
        let edit = Self.edit(Self.geometry(1920, 1080, 0, 0), zoom: [Self.zoom(1, 9, scale: 2, focus: .zero)])
        let list = Self.composer(edit, output: Size2D(width: 960, height: 540)).displayList(at: 5)
        #expect(Self.frame(list) == Rect2D(x: 0, y: 0, width: 960, height: 540))
    }

    @Test func aTenMinuteEditWith300CuesBuildsInUnder200ms() {
        var zoom: [ZoomSegment] = []
        var captions: [CaptionCue] = []
        for i in 0..<60 {
            zoom.append(Self.zoom(Double(i) * 10, Double(i) * 10 + 4, scale: 2, focus: Point2D(x: 300, y: 200)))
        }
        for i in 0..<300 { captions.append(Self.cue(Double(i) * 2, Double(i) * 2 + 1.8, Self.twoLines)) }
        let edit = Self.edit(zoom: zoom, captions: captions, duration: 600)
        let clock = ContinuousClock()
        let elapsed = clock.measure {
            _ = Self.composer(edit, output: Size2D(width: 2560, height: 1440), burn: true)
        }
        #expect(elapsed < .milliseconds(200), "took \(elapsed)")
    }
}

/// PR #45 final review I1, M1, M4.
@Suite struct FrameComposerReviewTests {
    /// Like Core Text's SF semibold: ascent about 0.95 f, descent about 0.24 f.
    struct TallMeasurer: TextMeasuring {
        func measure(_ line: String, font: FontDescriptor) -> TextLineMetrics {
            TextLineMetrics(
                width: 0.6 * font.size * Double(line.count), ascent: 0.952 * font.size, descent: 0.241 * font.size)
        }
    }

    static func boxes(_ list: DisplayList) -> [(top: Double, bottom: Double)] {
        list.commands.compactMap { command in
            guard case .fillPath(let path, _) = command else { return nil }
            let ys = path.elements.compactMap { element -> Double? in
                if case .move(let p) = element { return p.y }
                if case .line(let p) = element { return p.y }
                return nil
            }
            return (ys.min()!, ys.max()!)
        }
    }

    @Test func twoLineBoxesNeverOverlapWithTallMetrics() {
        let edit = FrameComposerTests.edit(
            FrameComposerTests.geometry(1920, 1080, 1920, 1080),
            captions: [FrameComposerTests.cue(1, 5, FrameComposerTests.twoLines)])
        let composer = FrameComposer(
            request: ComposerRequest(
                edit: edit, timeline: nil, outputSize: Size2D(width: 1920, height: 1080), burnCaptions: true,
                measurer: TallMeasurer()))
        let boxes = Self.boxes(composer.displayList(at: 3))
        #expect(boxes.count == 2)
        #expect(boxes[0].bottom <= boxes[1].top + 1e-9, "overlap \(boxes[0].bottom - boxes[1].top)")
        #expect(abs(boxes[1].bottom - 0.94 * 1080) < 1e-9)
    }

    @Test func theFrameIsPlacedPerAxis() {
        // 2560 × 1442 px over 1280 × 720 pt: y uses the height's own ratio, so the far corner meets the output edge.
        let edit = FrameComposerTests.edit(
            FrameComposerTests.geometry(2560, 1442, 1280, 720),
            zoom: [FrameComposerTests.zoom(1, 9, scale: 2.5, focus: Point2D(x: 1280, y: 720))])
        let list = FrameComposerTests.composer(edit, output: Size2D(width: 2560, height: 1442)).displayList(at: 5)
        let rect = FrameComposerTests.frame(list)!
        #expect(abs(rect.maxY - 1442) < 1e-6)
        #expect(abs(rect.maxX - 2560) < 1e-6)
    }

    @Test func aCaptionScaleHeightBelowOnePixelIsIgnored() {
        #expect(CaptionStyle.fontSize(outputHeight: 1080, scaleHeight: 0.99) == 49)
        #expect(CaptionStyle.fontSize(outputHeight: 1080, scaleHeight: 0.5) == 49)
        #expect(CaptionStyle.fontSize(outputHeight: 720, scaleHeight: 2880) == 18)
    }
}
