import BugeyeCore
import Foundation

/// The fixture timelines of spec §6, built in memory (plan P2), each with its source duration.
struct ZoomFixture {
    var name: String
    var builder: TimelineBuilder
    var duration: Double
    var kind: TimelineHeader.Target.Kind = .area

    var timeline: TimelineFile { builder.file(kind: kind) }
    var geometry: VideoGeometry { builder.geometry }
}

enum ZoomFixtures {
    static let toolbarButton = Rect2D(x: 0, y: 0, width: 40, height: 24)

    static func button(_ title: String, at x: Double, _ y: Double) -> TimelineElement {
        element("AXButton", title, frame: Rect2D(x: x - 20, y: y - 12, width: 40, height: 24))
    }

    /// Four toolbar clicks within 3 s: one 2× segment.
    static func clickBurst(scale: Double = 2) -> ZoomFixture {
        var b = TimelineBuilder(area: Size2D(width: 1440, height: 900), scale: scale)
        b.glide(0.5, 1.9, from: Point2D(x: 700, y: 500), to: Point2D(x: 100, y: 30), hz: 30)
        for (i, x) in [100.0, 160, 220, 280].enumerated() {
            let t = 2 + Double(i) * 0.8
            b.click(t, x, 30, element: button("B\(i)", at: x, 30))
            if i < 3 { b.glide(t + 0.1, t + 0.7, from: Point2D(x: x, y: 30), to: Point2D(x: x + 60, y: 30), hz: 30) }
        }
        b.glide(5, 7, from: Point2D(x: 280, y: 30), to: Point2D(x: 320, y: 120), hz: 30)
        return ZoomFixture(name: scale == 2 ? "click-burst" : "click-burst-1x", builder: b, duration: 12)
    }

    /// Clicks at opposite corners 1.5 s apart: two segments joined by a pan.
    static func twoCorners() -> ZoomFixture {
        var b = TimelineBuilder()
        b.click(2, 100, 100, element: button("A", at: 100, 100))
        b.glide(2.1, 3.5, from: Point2D(x: 100, y: 100), to: Point2D(x: 1340, y: 800), hz: 30)
        b.click(3.5, 1340, 800, element: button("B", at: 1340, 800))
        return ZoomFixture(name: "two-corners", builder: b, duration: 10)
    }

    /// Clicks 10 s apart: two segments with a return to 1× between.
    static func farApart() -> ZoomFixture {
        var b = TimelineBuilder()
        b.click(2, 300, 300)
        b.glide(3, 11, from: Point2D(x: 300, y: 300), to: Point2D(x: 900, y: 600), hz: 30)
        b.click(12, 900, 600)
        return ZoomFixture(name: "far-apart", builder: b, duration: 20)
    }

    /// A 3000 pt/s flick, then a click: the zoom starts after the flick.
    static func fastFlick() -> ZoomFixture {
        var b = TimelineBuilder()
        b.move(1, 100, 450)
        b.glide(2, 2.3, from: Point2D(x: 100, y: 450), to: Point2D(x: 1000, y: 450))
        b.click(2.3, 1000, 450)
        return ZoomFixture(name: "fast-flick", builder: b, duration: 8)
    }

    /// A click on a 1200 × 800 element: its frame is ignored.
    static func wideElement() -> ZoomFixture {
        var b = TimelineBuilder()
        b.click(
            2, 700, 400, element: element("AXWebArea", "Page", frame: Rect2D(x: 100, y: 50, width: 1200, height: 800)))
        return ZoomFixture(name: "wide-element", builder: b, duration: 8)
    }

    /// A click, then scrolls inside the viewport: the hold is extended.
    static func scrollRead() -> ZoomFixture {
        var b = TimelineBuilder()
        b.click(2, 700, 300)
        for i in 0..<12 { b.scroll(2.5 + Double(i) * 0.5, 700, 400) }
        return ZoomFixture(name: "scroll-read", builder: b, duration: 15)
    }

    /// A focus change mid-zoom: the zoom ends.
    static func appSwitch() -> ZoomFixture {
        var b = TimelineBuilder()
        b.focus(0, app: "com.apple.Safari", name: "Safari")
        b.click(2, 700, 300)
        for i in 0..<8 { b.scroll(2.5 + Double(i) * 0.5, 700, 400) }
        b.focus(4, app: "com.apple.Keynote", name: "Keynote")
        return ZoomFixture(name: "app-switch", builder: b, duration: 10)
    }

    /// A window recording: `area` lines don't change the plan.
    static func windowRecording() -> ZoomFixture {
        var b = TimelineBuilder(area: Size2D(width: 1000, height: 700))
        b.add(0, .area(Rect2D(x: 200, y: 100, width: 1000, height: 700)))
        b.click(2, 300, 200, element: button("OK", at: 300, 200))
        b.add(3, .area(Rect2D(x: 260, y: 120, width: 1000, height: 700)))
        b.click(3.5, 340, 220)
        return ZoomFixture(name: "window-recording", builder: b, duration: 9, kind: .window)
    }

    /// A pause (a jump cut) after a click: the zoom ends at the cut.
    static func pauseCut() -> ZoomFixture {
        var b = TimelineBuilder()
        b.click(2, 700, 300)
        b.scroll(3, 700, 300)
        b.pause(3.5)
        b.resume(3.5)
        b.scroll(4, 700, 300)
        return ZoomFixture(name: "pause-cut", builder: b, duration: 10)
    }

    /// Z17: a focus line 0.3 s after the only click: no segment.
    static func breakAfterClick() -> ZoomFixture {
        var b = TimelineBuilder()
        b.click(2, 700, 300)
        b.focus(2.3, app: "com.apple.Keynote", name: "Keynote")
        return ZoomFixture(name: "break-after-click", builder: b, duration: 8)
    }

    /// Z17: a focus line 0.5 s before a click: the segment starts at the line.
    static func breakBeforeClick() -> ZoomFixture {
        var b = TimelineBuilder()
        b.focus(1.5, app: "com.apple.Keynote", name: "Keynote")
        b.click(2, 700, 300)
        return ZoomFixture(name: "break-before-click", builder: b, duration: 8)
    }

    /// The Wave 1 privacy timeline (plan facts): a secure-field click, a text-field click, shortcuts.
    static func privacy() -> ZoomFixture {
        var b = TimelineBuilder()
        b.click(0, 250, 110, status: .withheld)
        b.click(
            1.5, 250, 310, element: element("AXTextField", nil, frame: Rect2D(x: 200, y: 300, width: 400, height: 24)))
        b.key(6, "S", [.cmd])
        b.key(6.05, "C", [.ctrl])
        b.key(6.1, "3", [.shift, .cmd])
        b.key(6.15, "Return", [])
        b.key(6.2, "Left", [])
        return ZoomFixture(name: "privacy", builder: b, duration: 7)
    }

    /// A seeded random demo of `minutes`, with flicks, clicks, scrolls, shortcuts, pauses and app switches.
    static func randomDemo(seed: UInt64, minutes: Double = 10, name: String = "ten-minute-demo") -> ZoomFixture {
        var g = SeededGenerator(seed: seed)
        let areas: [(Size2D, Double)] = [
            (Size2D(width: 1440, height: 900), 2), (Size2D(width: 1920, height: 1080), 1),
            (Size2D(width: 800, height: 600), 2),
        ]
        let (area, scale) = areas[Int(g.next() % 3)]
        var b = TimelineBuilder(area: area, scale: scale)
        let duration = minutes * 60
        var t = 0.0
        var p = Point2D(x: area.width / 2, y: area.height / 2)
        while t < duration {
            let roll = g.unit()
            if roll < 0.45 {
                let q = Point2D(x: g.range(0, area.width), y: g.range(0, area.height))
                let length = g.range(0.1, 1.5)
                b.glide(t, t + length, from: p, to: q, hz: 30)
                p = q
                t += length
            } else if roll < 0.75 {
                let frame: Rect2D? =
                    g.unit() < 0.5
                    ? Rect2D(
                        x: p.x - g.range(5, 400), y: p.y - g.range(5, 300), width: g.range(10, 900),
                        height: g.range(10, 700)) : nil
                if let frame, g.unit() < 0.8 {
                    b.click(
                        t, p.x, p.y, button: g.unit() < 0.9 ? .left : .right,
                        element: element("AXButton", "B", frame: frame))
                } else {
                    b.click(t, p.x, p.y, status: .none)
                }
                t += g.range(0.15, 1.5)
            } else if roll < 0.85 {
                b.scroll(t, p.x, p.y)
                t += g.range(0.05, 0.6)
            } else if roll < 0.9 {
                b.key(t, "S", [.cmd])
                t += g.range(0.1, 1)
            } else if roll < 0.95 {
                b.focus(t, app: "app\(g.next() % 3)", name: "App")
                t += g.range(0.05, 2)
            } else if roll < 0.97 {
                b.pause(t)
                b.resume(t)
                t += g.range(0.05, 1)
            } else {
                t += g.range(1, 6)
            }
        }
        return ZoomFixture(name: name, builder: b, duration: duration + g.range(0, 3))
    }

    static let named: [ZoomFixture] = [
        clickBurst(), twoCorners(), farApart(), fastFlick(), wideElement(), scrollRead(), appSwitch(),
        clickBurst(scale: 1), windowRecording(), pauseCut(), breakAfterClick(), breakBeforeClick(), privacy(),
        randomDemo(seed: 10),
    ]
}
