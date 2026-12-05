import Foundation

// The timeline window's document and its parts (contracts §4.2, N4). Every time is source time.

public struct ZoomSegment: Hashable, Codable, Sendable, Identifiable {
    /// Shorter segments are dropped by `normalized()`.
    public static let minimumDuration = 1.0
    public var id: UUID
    /// Source time, including the ease in and out (motion §5.2).
    public var range: MediaRange
    /// One of `VideoGeometry.zoomChoices` after normalising (nearest choice).
    public var scale: Double
    /// The point the zoom centres on, in recorded points (top-left of the area, y down).
    public var focus: Point2D
    /// The camera follows the pointer while zoomed (motion §5.3).
    public var followsPointer: Bool
    /// Planned and never edited. Re-plan Zoom replaces only automatic segments (timeline §5.4).
    public var isAutomatic: Bool

    public init(
        id: UUID = UUID(), range: MediaRange, scale: Double, focus: Point2D, followsPointer: Bool = false,
        isAutomatic: Bool
    ) {
        self.id = id
        self.range = range
        self.scale = scale
        self.focus = focus
        self.followsPointer = followsPointer
        self.isAutomatic = isAutomatic
    }
}

public struct CaptionCue: Hashable, Codable, Sendable, Identifiable {
    /// 2 lines × 42 (B4).
    public static let maxCharacters = 84
    public static let maxLineCharacters = 42
    public static let maxLines = 2
    /// Shorter cues are dropped by `normalized()`.
    public static let minimumDuration = 0.3

    public enum Kind: String, Hashable, Codable, Sendable { case speech, action, manual }

    public var id: UUID
    public var range: MediaRange
    /// One paragraph: no newline (lines are broken when drawn and in the .srt, motion §5.5). May be empty while edited.
    public var text: String
    public var kind: Kind

    public init(id: UUID = UUID(), range: MediaRange, text: String, kind: Kind) {
        self.id = id
        self.range = range
        self.text = text
        self.kind = kind
    }
}

/// Consecutive transcript words shown as one caption: words[firstWord…lastWord] (inclusive, global indices).
public struct CaptionSpan: Hashable, Codable, Sendable {
    public var firstWord: Int
    public var lastWord: Int
    public var text: String

    public init(firstWord: Int, lastWord: Int, text: String) {
        self.firstWord = firstWord
        self.lastWord = lastWord
        self.text = text
    }
}

/// Who made the current caption track.
public enum CaptionOrigin: String, Hashable, Codable, Sendable {
    case none, raw, onDevice, claude, mixed, actions
}

/// The timeline window's document (N4). Every time is source time.
public struct RecordingEdit: Hashable, Codable, Sendable {
    public static let version = 1
    /// Shorter trims are refused (design/04 §1.7).
    public static let minimumTrim = 0.1
    public var version: Int
    public var capture: CaptureID
    /// The source's duration, seconds.
    public var duration: Double
    public var geometry: VideoGeometry
    public var trim: MediaRange
    public var zoom: [ZoomSegment]
    public var captions: [CaptionCue]
    public var captionOrigin: CaptionOrigin
    /// Set by any caption edit in the window; an arriving `CaptionResult` then doesn't replace the track (timeline L8).
    public var captionsEdited: Bool

    /// Trim the whole source, no zoom, no captions, origin `.none`.
    public init(capture: CaptureID, duration: Double, geometry: VideoGeometry) {
        version = Self.version
        self.capture = capture
        self.duration = duration
        self.geometry = geometry
        trim = MediaRange(start: 0, end: duration)
        zoom = []
        captions = []
        captionOrigin = .none
        captionsEdited = false
    }

    /// trim.duration
    public var outputDuration: Double { trim.duration }

    /// The one rule set (N4), in this order:
    /// 1. A non-finite or ≤ 0 duration becomes 0.1. The trim is clamped into [0, duration]; shorter than
    ///    `minimumTrim` becomes the whole source.
    /// 2. Zoom: drop non-finite values; clamp ranges into [0, duration]; scale → the nearest of `geometry.zoomChoices`;
    ///    focus clamped into [0, pointSize]; sort by start; a segment starting before the previous one ends starts at
    ///    that end; drop segments shorter than `ZoomSegment.minimumDuration`.
    /// 3. Captions: text trimmed, runs of whitespace (newlines included) become one space; over `maxCharacters`, cut at
    ///    the last space at or before 84 (else at 84); clamp ranges; sort by start (ties by id); a cue starting before
    ///    the previous one ends starts at that end; drop cues shorter than `CaptionCue.minimumDuration`. Empty text is
    ///    kept (the window deletes it on deselect; exports skip it).
    /// Idempotent: normalized().normalized() == normalized().
    ///
    /// Plan rulings: non-finite caption ranges are dropped and non-finite trim bounds become the source's (P2); zoom
    /// ties sort by id too (P3); text length counts `Character`s (P4); minimums allow `tolerance`. "The previous one" is the last one kept.
    public func normalized() -> RecordingEdit {
        var result = self
        let duration = self.duration.isFinite && self.duration > 0 ? self.duration : 0.1
        result.duration = duration
        let source = MediaRange(start: 0, end: duration)

        let trim = self.trim.clamped(to: source)
        result.trim = trim.duration < Self.minimumTrim - Self.tolerance ? source : trim

        let choices = geometry.zoomChoices
        let points = geometry.pointSize
        let zooms =
            zoom
            .filter {
                $0.range.start.isFinite && $0.range.end.isFinite && $0.scale.isFinite && $0.focus.x.isFinite
                    && $0.focus.y.isFinite
            }
            .map { segment -> ZoomSegment in
                var segment = segment
                segment.range = segment.range.clamped(to: source)
                segment.scale = Self.nearest(segment.scale, in: choices)
                segment.focus = Point2D(
                    x: Self.clamp(segment.focus.x, upTo: points.width),
                    y: Self.clamp(segment.focus.y, upTo: points.height))
                return segment
            }
        result.zoom = Self.sequenced(zooms, minimum: ZoomSegment.minimumDuration, range: \.range, id: \.id)

        let cues =
            captions
            .filter { $0.range.start.isFinite && $0.range.end.isFinite }
            .map { cue -> CaptionCue in
                var cue = cue
                cue.text = Self.captionText(cue.text)
                cue.range = cue.range.clamped(to: source)
                return cue
            }
        result.captions = Self.sequenced(cues, minimum: CaptionCue.minimumDuration, range: \.range, id: \.id)
        return result
    }

    /// Minimums are compared with this slack, so 4.1 − 4 (0.0999…) counts as 0.1 (ledger ruling).
    static let tolerance = 1e-9

    private static func clamp(_ value: Double, upTo limit: Double) -> Double {
        Swift.min(Swift.max(value, 0), Swift.max(limit, 0))
    }

    /// The nearest choice; on a tie, the smaller one.
    private static func nearest(_ value: Double, in choices: [Double]) -> Double {
        choices.min { abs($0 - value) < abs($1 - value) } ?? value
    }

    /// Sorted by start (ties by id); each item starts no earlier than the last kept one ends; short ones dropped.
    private static func sequenced<Item>(
        _ items: [Item], minimum: Double, range: WritableKeyPath<Item, MediaRange>, id: KeyPath<Item, UUID>
    ) -> [Item] {
        let sorted = items.sorted {
            let a = $0[keyPath: range].start
            let b = $1[keyPath: range].start
            return a != b ? a < b : $0[keyPath: id].uuidString < $1[keyPath: id].uuidString
        }
        var kept: [Item] = []
        for var item in sorted {
            if let last = kept.last, item[keyPath: range].start < last[keyPath: range].end {
                item[keyPath: range].start = last[keyPath: range].end
            }
            if item[keyPath: range].duration >= minimum - tolerance { kept.append(item) }
        }
        return kept
    }

    /// Trimmed, whitespace runs collapsed to one space, at most `CaptionCue.maxCharacters` characters. Whitespace is
    /// found per Unicode scalar, and the cut is at the last whitespace `Character`: a combining mark after a space fuses
    /// with it into one grapheme, and a per-`Character` split would drop it on a second pass (final review I1).
    static func captionText(_ text: String) -> String {
        var collapsed = String.UnicodeScalarView()
        var pendingSpace = false
        for scalar in text.unicodeScalars {
            if scalar.properties.isWhitespace {
                pendingSpace = !collapsed.isEmpty
            } else {
                if pendingSpace { collapsed.append(" ") }
                pendingSpace = false
                collapsed.append(scalar)
            }
        }
        let result = String(collapsed)
        let limit = CaptionCue.maxCharacters
        guard result.count > limit else { return result }
        let characters = Array(result)
        if let space = characters[...limit].lastIndex(where: { $0.isWhitespace }) {
            return String(characters[..<space])
        }
        return String(characters[..<limit])
    }
}
