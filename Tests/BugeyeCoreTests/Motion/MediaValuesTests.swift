import BugeyeCore
import Foundation
import Testing

@Suite struct MediaRangeTests {
    @Test func durationIsNeverNegative() {
        #expect(MediaRange(start: 1, end: 3.5).duration == 2.5)
        #expect(MediaRange(start: 3, end: 1).duration == 0)
    }

    @Test func containsIsHalfOpen() {
        let range = MediaRange(start: 1, end: 2)
        #expect(range.contains(1))
        #expect(range.contains(1.999))
        #expect(!range.contains(2))
        #expect(!range.contains(0.999))
    }

    @Test func clampedStaysInsideTheBounds() {
        let bounds = MediaRange(start: 0, end: 10)
        #expect(MediaRange(start: 2, end: 4).clamped(to: bounds) == MediaRange(start: 2, end: 4))
        #expect(MediaRange(start: -3, end: 12).clamped(to: bounds) == MediaRange(start: 0, end: 10))
        #expect(MediaRange(start: 11, end: 15).clamped(to: bounds) == MediaRange(start: 10, end: 10))
        #expect(MediaRange(start: 6, end: 3).clamped(to: bounds) == MediaRange(start: 6, end: 6))
    }

    @Test func clampedMapsNonFiniteBoundsToTheBounds() {
        let bounds = MediaRange(start: 0, end: 10)
        #expect(MediaRange(start: .nan, end: .nan).clamped(to: bounds) == MediaRange(start: 0, end: 10))
        #expect(MediaRange(start: -.infinity, end: .infinity).clamped(to: bounds) == MediaRange(start: 0, end: 10))
        #expect(MediaRange(start: 4, end: .nan).clamped(to: bounds) == MediaRange(start: 4, end: 10))
    }

    @Test func roundTripsThroughCodable() throws {
        let range = MediaRange(start: 0.25, end: 9.5)
        #expect(try JSONDecoder().decode(MediaRange.self, from: JSONEncoder().encode(range)) == range)
    }
}

@Suite struct SpeechTranscriptTests {
    @Test func defaultsToVersionOneAndAmericanEnglish() {
        let transcript = SpeechTranscript(words: [])
        #expect(SpeechTranscript.version == 1)
        #expect(transcript.version == 1)
        #expect(transcript.locale == "en-US")
        #expect(!transcript.hasSpeech)
    }

    @Test func hasSpeechWithWords() {
        let word = SpokenWord(text: "Save,", range: MediaRange(start: 1, end: 1.4), confidence: 0.9)
        #expect(SpeechTranscript(words: [word]).hasSpeech)
        #expect(SpokenWord(text: "a", range: MediaRange(start: 0, end: 1)).confidence == nil)
    }

    @Test func roundTripsThroughCodable() throws {
        let transcript = SpeechTranscript(
            locale: "en-GB",
            words: [
                SpokenWord(text: "Open", range: MediaRange(start: 0, end: 0.5), confidence: 0.75),
                SpokenWord(text: "Keynote.", range: MediaRange(start: 0.5, end: 1.2)),
            ])
        let decoded = try JSONDecoder().decode(SpeechTranscript.self, from: JSONEncoder().encode(transcript))
        #expect(decoded == transcript)
    }
}

@Suite struct VideoGeometryTests {
    func geometry(pixelsPerPoint ratio: Double) -> VideoGeometry {
        VideoGeometry(
            pixelSize: Size2D(width: 1000 * ratio, height: 500 * ratio), pointSize: Size2D(width: 1000, height: 500),
            frameRate: 60)
    }

    @Test func aOneXSourceZoomsLess() {
        let g = geometry(pixelsPerPoint: 1)
        #expect(g.pixelsPerPoint == 1)
        #expect(g.zoomChoices == [1.25, 1.5])
        #expect(g.defaultZoom == 1.5)
    }

    @Test func justBelowOnePointFiveIsStillOneX() {
        let g = geometry(pixelsPerPoint: 1.49)
        #expect(abs(g.pixelsPerPoint - 1.49) < 1e-9)
        #expect(g.zoomChoices == [1.25, 1.5])
        #expect(g.defaultZoom == 1.5)
    }

    @Test func onePointFiveIsRetina() {
        let g = geometry(pixelsPerPoint: 1.5)
        #expect(g.pixelsPerPoint == 1.5)
        #expect(g.zoomChoices == [1.5, 2, 2.5])
        #expect(g.defaultZoom == 2)
    }

    @Test func twoXIsRetina() {
        let g = geometry(pixelsPerPoint: 2)
        #expect(g.pixelsPerPoint == 2)
        #expect(g.zoomChoices == [1.5, 2, 2.5])
        #expect(g.defaultZoom == 2)
    }

    @Test func emptyPointsCountAsOneX() {
        let g = VideoGeometry(pixelSize: Size2D(width: 2560, height: 1440), pointSize: .zero, frameRate: 30)
        #expect(g.pixelsPerPoint == 1)
        #expect(g.zoomChoices == [1.25, 1.5])
    }

    @Test func roundTripsThroughCodable() throws {
        let g = geometry(pixelsPerPoint: 2)
        #expect(try JSONDecoder().decode(VideoGeometry.self, from: JSONEncoder().encode(g)) == g)
    }
}
