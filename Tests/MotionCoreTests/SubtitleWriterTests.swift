import BugeyeCore
import Foundation
import MotionCore
import Testing

/// Spec §5.8.
@Suite struct SubtitleWriterTests {
    static func edit(_ cues: [CaptionCue], trim: MediaRange? = nil, duration: Double = 20) -> RecordingEdit {
        var edit = RecordingEdit(
            capture: CaptureID(), duration: duration,
            geometry: VideoGeometry(
                pixelSize: Size2D(width: 2880, height: 1800), pointSize: Size2D(width: 1440, height: 900),
                frameRate: 60))
        edit.captions = cues
        if let trim { edit.trim = trim }
        return edit
    }

    static func cue(_ start: Double, _ end: Double, _ text: String) -> CaptionCue {
        CaptionCue(range: MediaRange(start: start, end: end), text: text, kind: .speech)
    }

    @Test func theGoldenFileByteForByte() throws {
        let edit = Self.edit(
            [
                Self.cue(0.5, 1.1, "Before the trim, barely visible."),
                Self.cue(2, 4.5, "Hello world."),
                Self.cue(5, 9.25, "Now we open the settings and pick a new theme for the editor."),
                Self.cue(9.5, 10, ""),
                Self.cue(10.2, 13.0005, "Press ⌘S to save."),
                Self.cue(14, 16, "Clipped by the trim's end."),
                Self.cue(16, 17, "After the trim."),
            ], trim: MediaRange(start: 1, end: 15))
        let srt = SubtitleWriter.subtitles(edit)
        if Goldens.recording {
            try Goldens.write(Data(srt.utf8), "srt/trimmed.srt")
            return
        }
        #expect(Data(srt.utf8) == (try Goldens.read("srt/trimmed.srt")), "produced:\n\(srt)")
    }

    @Test func theFormatIsExact() {
        let srt = SubtitleWriter.subtitles(Self.edit([Self.cue(1, 2.5, "One."), Self.cue(3, 4, "Two.")]))
        #expect(srt == "1\n00:00:01,000 --> 00:00:02,500\nOne.\n\n2\n00:00:03,000 --> 00:00:04,000\nTwo.\n")
        #expect(!srt.hasPrefix("\u{FEFF}"))
        #expect(!srt.contains("\r"))
    }

    @Test func noCuesIsTheEmptyString() {
        #expect(SubtitleWriter.subtitles(Self.edit([])) == "")
        #expect(SubtitleWriter.subtitles(Self.edit([Self.cue(1, 2, "")])) == "")
    }

    @Test func timesAreRelativeToTheTrimAndClipped() {
        let srt = SubtitleWriter.subtitles(Self.edit([Self.cue(3, 9, "Hi.")], trim: MediaRange(start: 4, end: 8)))
        #expect(srt == "1\n00:00:00,000 --> 00:00:04,000\nHi.\n")
    }

    @Test func cuesVisibleForLessThanAFifthOfASecondAreSkipped() {
        let srt = SubtitleWriter.subtitles(
            Self.edit([Self.cue(3, 4.19, "Gone."), Self.cue(5, 6, "Kept.")], trim: MediaRange(start: 4, end: 8)))
        #expect(srt == "1\n00:00:01,000 --> 00:00:02,000\nKept.\n")
    }

    @Test func millisecondsRoundHalfUp() {
        #expect(SubtitleWriter.timestamp(0) == "00:00:00,000")
        #expect(SubtitleWriter.timestamp(1.0005) == "00:00:01,001")
        #expect(SubtitleWriter.timestamp(1.0004) == "00:00:01,000")
        #expect(SubtitleWriter.timestamp(59.9996) == "00:01:00,000")
        #expect(SubtitleWriter.timestamp(3725.25) == "01:02:05,250")
    }
}
