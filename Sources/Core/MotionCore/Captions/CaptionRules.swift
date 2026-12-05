import BugeyeCore

/// Every caption constant (spec §5.5, §5.7, §5.8; Z3, Z10, Z16). Tuning after the manual pass changes these only.
public enum CaptionRules {
    /// A pause this long splits draft spans, seconds.
    public static let pauseSplit = 0.7
    /// At most this much speech in one draft span, seconds.
    public static let maxDraftSpeech = 6.0
    /// A sentence end splits once the span has lasted this long, seconds.
    public static let sentenceMinimum = 1.0
    /// A comma splits once the span is this many characters long.
    public static let softBreakLength = 60
    /// A draft span never passes this many characters (2 × 42).
    public static let maxDraftCharacters = CaptionCue.maxCharacters
    /// A cue stays this long after its last word, seconds.
    public static let linger = 0.3
    /// The shortest a speech cue shows, seconds.
    public static let minimumShow = 1.0
    /// Characters read a second.
    public static let readingRate = 17.0
    /// A cue ends at most this long after its start, unless the speech itself is longer, seconds.
    public static let maxBeyondSpeech = 7.0
    /// Two frames at 24 fps between cues, seconds.
    public static let gap = 0.083
    /// An action cue starts this long before its event, seconds (Z16).
    public static let actionLead = 0.2
    /// An action cue's provisional length, seconds.
    public static let actionShow = 2.0
    /// The same action again within this long extends the cue, seconds.
    public static let actionRepeat = 2.0
    /// An extended action cue ends this long after the repeated event, seconds.
    public static let actionExtend = 1.8
    /// Action cues cut shorter than this are dropped, seconds.
    public static let actionMinimum = 0.6
    /// Element titles over this many characters are cut to one less plus "…" (Z13).
    public static let maxNameLength = 40
    /// `.srt` cues visible for less than this are skipped, seconds (Z14).
    public static let subtitleMinimum = 0.2
}
