import Foundation

// Wave 2's shared media values (contracts §4.1). Every time is source time: seconds from the source's first frame.

/// A span of source time, in seconds from the source's first frame.
public struct MediaRange: Hashable, Codable, Sendable {
    public var start: Double
    public var end: Double

    public init(start: Double, end: Double) {
        self.start = start
        self.end = end
    }

    /// max(0, end − start).
    public var duration: Double { max(0, end - start) }

    /// start ≤ t < end.
    public func contains(_ t: Double) -> Bool { start <= t && t < end }

    /// Clamped into `bounds`; end ≥ start. A NaN start becomes `bounds.start`, a NaN end `bounds.end` (plan P2).
    public func clamped(to bounds: MediaRange) -> MediaRange {
        func clamp(_ value: Double, ifNaN fallback: Double) -> Double {
            if value.isNaN { return fallback }
            return Swift.min(Swift.max(value, bounds.start), bounds.end)
        }
        let start = clamp(start, ifNaN: bounds.start)
        let end = clamp(end, ifNaN: bounds.end)
        return MediaRange(start: start, end: Swift.max(start, end))
    }
}

/// One recognised word (N5). `text` may carry punctuation the recogniser attached ("Save,").
public struct SpokenWord: Hashable, Codable, Sendable {
    public var text: String
    public var range: MediaRange
    public var confidence: Double?

    public init(text: String, range: MediaRange, confidence: Double? = nil) {
        self.text = text
        self.range = range
        self.confidence = confidence
    }
}

public struct SpeechTranscript: Hashable, Codable, Sendable {
    public static let version = 1
    public var version: Int
    /// "en-US" (B3).
    public var locale: String
    /// In time order, non-overlapping.
    public var words: [SpokenWord]

    public init(locale: String = "en-US", words: [SpokenWord]) {
        version = Self.version
        self.locale = locale
        self.words = words
    }

    /// !words.isEmpty
    public var hasSpeech: Bool { !words.isEmpty }
}

/// Source pixels and recorded points of one recording.
public struct VideoGeometry: Hashable, Codable, Sendable {
    /// The video track's natural size, pixels.
    public var pixelSize: Size2D
    /// The recorded area in points: the timeline header's area size, else pixelSize ÷ the capture's pixelsPerPoint.
    public var pointSize: Size2D
    public var frameRate: Double

    public init(pixelSize: Size2D, pointSize: Size2D, frameRate: Double) {
        self.pixelSize = pixelSize
        self.pointSize = pointSize
        self.frameRate = frameRate
    }

    /// pixelSize.width ÷ pointSize.width (1 when pointSize is empty, or the quotient isn't finite and positive,
    /// plan P5). Below 1.5 the source is a 1× display.
    public var pixelsPerPoint: Double {
        guard pointSize.width > 0 else { return 1 }
        let ratio = pixelSize.width / pointSize.width
        return ratio.isFinite && ratio > 0 ? ratio : 1
    }

    /// The scales a zoom may have: [1.5, 2, 2.5] when pixelsPerPoint ≥ 1.5, else [1.25, 1.5].
    public var zoomChoices: [Double] { pixelsPerPoint >= 1.5 ? [1.5, 2, 2.5] : [1.25, 1.5] }

    /// 2 when pixelsPerPoint ≥ 1.5, else 1.5 (motion Z4).
    public var defaultZoom: Double { pixelsPerPoint >= 1.5 ? 2 : 1.5 }
}
