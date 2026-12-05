import BugeyeCore
import Foundation
import Testing

/// A seeded generator, so the idempotence test is reproducible (SplitMix64).
struct SeededGenerator: RandomNumberGenerator {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

@Suite struct RecordingEditTests {
    static let retina = VideoGeometry(
        pixelSize: Size2D(width: 2560, height: 1440), pointSize: Size2D(width: 1280, height: 720), frameRate: 60)
    static let oneX = VideoGeometry(
        pixelSize: Size2D(width: 1920, height: 1080), pointSize: Size2D(width: 1920, height: 1080), frameRate: 30)
    let capture = CaptureID(UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!)

    func edit(duration: Double = 20, geometry: VideoGeometry = Self.retina) -> RecordingEdit {
        RecordingEdit(capture: capture, duration: duration, geometry: geometry)
    }

    func zoom(_ start: Double, _ end: Double, scale: Double = 2, focus: Point2D = Point2D(x: 100, y: 100))
        -> ZoomSegment
    {
        ZoomSegment(range: MediaRange(start: start, end: end), scale: scale, focus: focus, isAutomatic: true)
    }

    func cue(_ start: Double, _ end: Double, _ text: String = "Click Save", id: UUID = UUID()) -> CaptionCue {
        CaptionCue(id: id, range: MediaRange(start: start, end: end), text: text, kind: .speech)
    }

    // MARK: init

    @Test func aNewDocumentTrimsTheWholeSourceWithNothingOnIt() {
        let e = edit(duration: 12.5)
        #expect(RecordingEdit.version == 1)
        #expect(e.version == 1)
        #expect(e.capture == capture)
        #expect(e.duration == 12.5)
        #expect(e.trim == MediaRange(start: 0, end: 12.5))
        #expect(e.zoom.isEmpty && e.captions.isEmpty)
        #expect(e.captionOrigin == .none)
        #expect(!e.captionsEdited)
        #expect(e.outputDuration == 12.5)
    }

    @Test func outputDurationIsTheTrimsDuration() {
        var e = edit()
        e.trim = MediaRange(start: 2, end: 7.5)
        #expect(e.outputDuration == 5.5)
    }

    @Test func constantsMatchTheSpec() {
        #expect(RecordingEdit.minimumTrim == 0.1)
        #expect(ZoomSegment.minimumDuration == 1.0)
        #expect(CaptionCue.maxCharacters == 84)
        #expect(CaptionCue.maxLineCharacters == 42)
        #expect(CaptionCue.maxLines == 2)
        #expect(CaptionCue.minimumDuration == 0.3)
        #expect(
            ZoomSegment(range: MediaRange(start: 0, end: 1), scale: 2, focus: .zero, isAutomatic: false)
                .followsPointer == false)
    }

    // MARK: rule 1, duration and trim

    @Test func aNonFiniteOrNonPositiveDurationBecomesATenth() {
        for bad in [0, -3, Double.nan, Double.infinity] {
            var e = edit()
            e.duration = bad
            let n = e.normalized()
            #expect(n.duration == 0.1, "duration \(bad)")
            #expect(n.trim == MediaRange(start: 0, end: 0.1), "duration \(bad)")
        }
    }

    @Test func theTrimIsClampedIntoTheSource() {
        var e = edit(duration: 10)
        e.trim = MediaRange(start: -2, end: 14)
        #expect(e.normalized().trim == MediaRange(start: 0, end: 10))
        e.trim = MediaRange(start: 3, end: 8)
        #expect(e.normalized().trim == MediaRange(start: 3, end: 8))
    }

    @Test func aTrimShorterThanTheMinimumBecomesTheWholeSource() {
        var e = edit(duration: 10)
        e.trim = MediaRange(start: 4, end: 4.05)
        #expect(e.normalized().trim == MediaRange(start: 0, end: 10))
        e.trim = MediaRange(start: 12, end: 13)
        #expect(e.normalized().trim == MediaRange(start: 0, end: 10))
        e.trim = MediaRange(start: 4, end: 4.1)
        #expect(e.normalized().trim == MediaRange(start: 4, end: 4.1))
    }

    @Test func aNonFiniteTrimBoundBecomesTheSourcesBound() {
        var e = edit(duration: 10)
        e.trim = MediaRange(start: .nan, end: 6)
        #expect(e.normalized().trim == MediaRange(start: 0, end: 6))
        e.trim = MediaRange(start: 2, end: .nan)
        #expect(e.normalized().trim == MediaRange(start: 2, end: 10))
    }

    // MARK: rule 2, zoom

    @Test func zoomSegmentsWithNonFiniteValuesAreDropped() {
        var e = edit()
        e.zoom = [
            zoom(.nan, 3), zoom(1, .infinity), zoom(1, 3, scale: .nan),
            zoom(1, 3, focus: Point2D(x: .nan, y: 0)), zoom(1, 3, focus: Point2D(x: 0, y: .infinity)), zoom(5, 8),
        ]
        #expect(e.normalized().zoom.map(\.range) == [MediaRange(start: 5, end: 8)])
    }

    @Test func zoomRangesAreClampedIntoTheSource() {
        var e = edit(duration: 10)
        e.zoom = [zoom(-2, 3), zoom(8, 15)]
        #expect(e.normalized().zoom.map(\.range) == [MediaRange(start: 0, end: 3), MediaRange(start: 8, end: 10)])
    }

    @Test func scaleSnapsToTheNearestChoice() {
        var e = edit()
        e.zoom = [zoom(0, 2, scale: 1), zoom(2, 4, scale: 2.2), zoom(4, 6, scale: 2.3), zoom(6, 8, scale: 9)]
        #expect(e.normalized().zoom.map(\.scale) == [1.5, 2, 2.5, 2.5])
        var oneX = edit(geometry: Self.oneX)
        oneX.zoom = [zoom(0, 2, scale: 1), zoom(2, 4, scale: 2), zoom(4, 6, scale: 1.4)]
        #expect(oneX.normalized().zoom.map(\.scale) == [1.25, 1.5, 1.5])
    }

    @Test func focusIsClampedIntoTheRecordedPoints() {
        var e = edit()
        e.zoom = [zoom(0, 2, focus: Point2D(x: -10, y: 900)), zoom(3, 5, focus: Point2D(x: 2000, y: 10))]
        #expect(e.normalized().zoom.map(\.focus) == [Point2D(x: 0, y: 720), Point2D(x: 1280, y: 10)])
    }

    @Test func zoomIsSortedByStartWithTiesByID() {
        let low = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let high = UUID(uuidString: "FFFFFFFF-0000-0000-0000-000000000001")!
        var e = edit()
        var a = zoom(6, 9)
        var b = zoom(1, 3)
        a.id = high
        b.id = low
        e.zoom = [a, b]
        #expect(e.normalized().zoom.map(\.id) == [low, high])
        // Same start: the lower id first, then the other starts where it ends.
        var c = zoom(1, 4)
        c.id = high
        e.zoom = [c, b]
        #expect(e.normalized().zoom.map(\.range) == [MediaRange(start: 1, end: 3), MediaRange(start: 3, end: 4)])
    }

    @Test func anOverlappingSegmentStartsWhereThePreviousEnds() {
        var e = edit()
        e.zoom = [zoom(1, 5), zoom(3, 8)]
        #expect(e.normalized().zoom.map(\.range) == [MediaRange(start: 1, end: 5), MediaRange(start: 5, end: 8)])
    }

    @Test func segmentsShorterThanTheMinimumAreDropped() {
        var e = edit()
        e.zoom = [zoom(1, 1.9), zoom(3, 4)]
        #expect(e.normalized().zoom.map(\.range) == [MediaRange(start: 3, end: 4)])
    }

    @Test func aSegmentPushedTooShortIsDroppedAndTheNextComparesWithTheLastKept() {
        var e = edit()
        // B is pushed to 5…5.5 and dropped; C (4.5…9) is compared with A and starts at 5.
        e.zoom = [zoom(1, 5), zoom(2, 5.5), zoom(4.5, 9)]
        #expect(e.normalized().zoom.map(\.range) == [MediaRange(start: 1, end: 5), MediaRange(start: 5, end: 9)])
    }

    // MARK: rule 3, captions

    @Test func captionTextIsTrimmedAndWhitespaceCollapsed() {
        var e = edit()
        e.captions = [cue(1, 2, "  Open\n the \t settings\r\n\n now  ")]
        #expect(e.normalized().captions.map(\.text) == ["Open the settings now"])
    }

    @Test func longTextIsCutAtTheLastSpaceAtOrBefore84() {
        var e = edit()
        let words = Array(repeating: "abcdefghi", count: 12).joined(separator: " ")  // 119 characters
        e.captions = [cue(1, 2, words)]
        let text = e.normalized().captions[0].text
        #expect(text == Array(repeating: "abcdefghi", count: 8).joined(separator: " "))  // 79 characters
        // A space exactly at index 84 keeps 84 characters.
        let exact = String(repeating: "a", count: 84) + " tail"
        e.captions = [cue(1, 2, exact)]
        #expect(e.normalized().captions[0].text == String(repeating: "a", count: 84))
    }

    @Test func longTextWithoutASpaceIsCutAt84() {
        var e = edit()
        e.captions = [cue(1, 2, String(repeating: "é", count: 100))]
        #expect(e.normalized().captions[0].text == String(repeating: "é", count: 84))
        e.captions = [cue(1, 2, String(repeating: "x", count: 84))]
        #expect(e.normalized().captions[0].text.count == 84)
    }

    @Test func captionRangesAreClampedAndNonFiniteOnesDropped() {
        var e = edit(duration: 10)
        e.captions = [cue(-1, 2), cue(9, 12), cue(.nan, 3), cue(4, .infinity)]
        #expect(
            e.normalized().captions.map(\.range) == [MediaRange(start: 0, end: 2), MediaRange(start: 9, end: 10)])
    }

    @Test func captionsAreSortedByStartWithTiesByID() {
        let low = UUID(uuidString: "00000000-0000-0000-0000-000000000001")!
        let high = UUID(uuidString: "FFFFFFFF-0000-0000-0000-000000000001")!
        var e = edit()
        e.captions = [cue(1, 3, "b", id: high), cue(1, 2, "a", id: low), cue(0, 0.5, "first")]
        let n = e.normalized().captions
        #expect(n.map(\.text) == ["first", "a", "b"])
        #expect(
            n.map(\.range) == [
                MediaRange(start: 0, end: 0.5), MediaRange(start: 1, end: 2), MediaRange(start: 2, end: 3),
            ])
    }

    @Test func anOverlappingCueStartsWhereThePreviousEndsAndShortOnesAreDropped() {
        var e = edit()
        e.captions = [cue(1, 3), cue(2, 3.2), cue(2.5, 4), cue(5, 5.29)]
        #expect(
            e.normalized().captions.map(\.range) == [MediaRange(start: 1, end: 3), MediaRange(start: 3, end: 4)])
    }

    @Test func emptyTextIsKept() {
        var e = edit()
        e.captions = [cue(1, 2, "   ")]
        #expect(e.normalized().captions.map(\.text) == [""])
    }

    @Test func normalizedLeavesTheOtherFieldsAlone() {
        var e = edit()
        e.captionOrigin = .mixed
        e.captionsEdited = true
        let n = e.normalized()
        #expect(n.captionOrigin == .mixed && n.captionsEdited && n.capture == capture && n.geometry == Self.retina)
    }

    // MARK: idempotence

    @Test func normalizingTwiceChangesNothing() {
        var rng = SeededGenerator(seed: 20_261_205)
        let pieces = ["Save", "the", " ", "\n", "Keynote", "⌘S", "é", "  ", String(repeating: "w", count: 30)]
        func value(_ range: ClosedRange<Double>) -> Double {
            switch Int.random(in: 0..<20, using: &rng) {
            case 0: .nan
            case 1: .infinity
            case 2: -.infinity
            default: Double.random(in: range, using: &rng)
            }
        }
        for _ in 0..<200 {
            let geometry = Bool.random(using: &rng) ? Self.retina : Self.oneX
            var e = RecordingEdit(capture: capture, duration: value(-5...60), geometry: geometry)
            e.trim = MediaRange(start: value(-5...65), end: value(-5...65))
            e.zoom = (0..<Int.random(in: 0...12, using: &rng)).map { _ in
                let start = value(-5...65)
                return ZoomSegment(
                    range: MediaRange(start: start, end: start + value(-1...6)), scale: value(0...4),
                    focus: Point2D(x: value(-100...2000), y: value(-100...1000)),
                    followsPointer: Bool.random(using: &rng), isAutomatic: Bool.random(using: &rng))
            }
            e.captions = (0..<Int.random(in: 0...12, using: &rng)).map { _ in
                let start = value(-5...65)
                let text = (0..<Int.random(in: 0...14, using: &rng)).map { _ in pieces.randomElement(using: &rng)! }
                    .joined(separator: Bool.random(using: &rng) ? " " : "")
                return CaptionCue(
                    range: MediaRange(start: start, end: start + value(-1...4)), text: text,
                    kind: [.speech, .action, .manual].randomElement(using: &rng)!)
            }
            let once = e.normalized()
            #expect(once.normalized() == once)
            #expect(once.captions.allSatisfy { $0.text.count <= CaptionCue.maxCharacters })
            #expect(once.zoom.allSatisfy { $0.range.duration >= ZoomSegment.minimumDuration })
        }
    }

    // MARK: Codable

    @Test func everyTypeRoundTripsThroughCodable() throws {
        var e = edit()
        e.trim = MediaRange(start: 1, end: 9)
        e.zoom = [zoom(1, 4)]
        e.captions = [cue(1, 2), CaptionCue(range: MediaRange(start: 3, end: 4), text: "Press ⌘S", kind: .action)]
        e.captionOrigin = .claude
        e.captionsEdited = true
        let decoded = try JSONDecoder().decode(RecordingEdit.self, from: JSONEncoder().encode(e))
        #expect(decoded == e)
        let span = CaptionSpan(firstWord: 0, lastWord: 4, text: "Open the settings and click")
        #expect(try JSONDecoder().decode(CaptionSpan.self, from: JSONEncoder().encode(span)) == span)
        for origin in [CaptionOrigin.none, .raw, .onDevice, .claude, .mixed, .actions] {
            #expect(try JSONDecoder().decode(CaptionOrigin.self, from: JSONEncoder().encode(origin)) == origin)
        }
        #expect(CaptionCue.Kind.allCasesForTest.map(\.rawValue) == ["speech", "action", "manual"])
    }

    @Test func aDocumentWithAnUnknownKeyStillDecodes() throws {
        let e = edit(duration: 5)
        var object = try #require(
            try JSONSerialization.jsonObject(with: JSONEncoder().encode(e)) as? [String: Any])
        object["chapters"] = ["a", "b"]
        let data = try JSONSerialization.data(withJSONObject: object)
        #expect(try JSONDecoder().decode(RecordingEdit.self, from: data) == e)
    }
}

extension CaptionCue.Kind {
    static let allCasesForTest: [CaptionCue.Kind] = [.speech, .action, .manual]
}

@Suite struct RecordingEditToleranceTests {
    @Test func minimumsAllowFloatingPointSlack() {
        var e = RecordingEdit(
            capture: CaptureID(), duration: 20,
            geometry: VideoGeometry(
                pixelSize: Size2D(width: 100, height: 100), pointSize: Size2D(width: 100, height: 100), frameRate: 30))
        e.zoom = [ZoomSegment(range: MediaRange(start: 0.7, end: 1.7), scale: 1.5, focus: .zero, isAutomatic: true)]
        e.captions = [CaptionCue(range: MediaRange(start: 0.1, end: 0.4), text: "a", kind: .manual)]
        let n = e.normalized()
        #expect(n.zoom.count == 1)  // 1.7 − 0.7 = 0.99999…
        #expect(n.captions.count == 1)  // 0.4 − 0.1 = 0.30000000000000004, and 0.3 exactly
    }
}

/// Final review I1: whitespace followed by a combining mark fuses with the joining space into one grapheme; a second
/// pass must not change it.
@Suite struct RecordingEditCombiningMarkTests {
    func normalizedTwice(_ text: String) -> (String, String) {
        var e = RecordingEdit(
            capture: CaptureID(), duration: 10,
            geometry: VideoGeometry(
                pixelSize: Size2D(width: 100, height: 100), pointSize: Size2D(width: 100, height: 100), frameRate: 30))
        e.captions = [CaptionCue(range: MediaRange(start: 0, end: 1), text: text, kind: .manual)]
        let once = e.normalized()
        return (once.captions[0].text, once.normalized().captions[0].text)
    }

    @Test(arguments: [
        "Click\n\u{0301}Save", "x\t\u{200D}y",
        String(repeating: "a", count: 83) + "\n\u{0301}" + String(repeating: "b", count: 10),
        "  \u{20E3}lead", "trail \u{0301}",
    ])
    func combiningMarksAfterWhitespaceStayIdempotent(_ text: String) {
        let (once, twice) = normalizedTwice(text)
        #expect(once == twice)
        #expect(once.count <= CaptionCue.maxCharacters)
    }
}
