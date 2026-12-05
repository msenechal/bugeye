import BugeyeCore
import Foundation
import Testing

@Suite struct MotionSeamTests {
    struct Measurer: TextMeasuring {
        func measure(_ line: String, font: FontDescriptor) -> TextLineMetrics {
            TextLineMetrics(width: Double(line.count), ascent: 1, descent: 1)
        }
    }

    @Test func theFrameImageIDIsFrame() {
        #expect(FrameImage.id == "frame")
    }

    @Test func captionScaleHeightDefaultsToNil() {
        let edit = RecordingEdit(
            capture: CaptureID(), duration: 3,
            geometry: VideoGeometry(
                pixelSize: Size2D(width: 4, height: 4), pointSize: Size2D(width: 2, height: 2), frameRate: 30))
        let request = ComposerRequest(
            edit: edit, timeline: nil, outputSize: Size2D(width: 480, height: 270), burnCaptions: true,
            measurer: Measurer())
        #expect(request.captionScaleHeight == nil)
        let preview = ComposerRequest(
            edit: edit, timeline: nil, outputSize: Size2D(width: 480, height: 270), burnCaptions: true,
            measurer: Measurer(), captionScaleHeight: 1440)
        #expect(preview.captionScaleHeight == 1440)
        #expect(preview.outputSize == Size2D(width: 480, height: 270) && preview.burnCaptions)
    }
}

@Suite struct CaptionStringsTests {
    @Test func claudePhrasesAreSettled() {
        let phrases: [ClaudeFallbackReason: String] = [
            .noKey: "no API key is saved",
            .keyRejected: "the API key was rejected",
            .unreachable: "Anthropic couldn't be reached",
            .refused: "Anthropic refused the request",
            .declined: "Claude declined",
            .unusable: "Claude's answer couldn't be used",
        ]
        for (reason, phrase) in phrases { #expect(reason.phrase == phrase) }
        #expect(phrases.count == 6)
    }

    @Test func onDevicePhrasesAreSettled() {
        let phrases: [OnDeviceFallbackReason: String] = [
            .appleIntelligenceOff: "Apple Intelligence is off",
            .notSupported: "this Mac can't run Apple Intelligence",
            .notReady: "Apple Intelligence is still getting ready",
            .failed: "the on-device model couldn't clean them up",
            .busy: "Apple Intelligence was busy",
        ]
        for (reason, phrase) in phrases { #expect(reason.phrase == phrase) }
        #expect(phrases.count == 5)
    }

    @Test func noticeMessagesAreSettled() {
        #expect(
            CaptionNotice.cleanedByClaude.message
                == "Captions cleaned up by Claude. Sent: transcript text and matching on-screen words.")
        #expect(CaptionNotice.cleanedOnDevice.message == "Captions cleaned up on this Mac.")
        #expect(
            CaptionNotice.claudeFellBack(.unreachable).message
                == "Claude couldn't clean up the captions (Anthropic couldn't be reached), so this Mac did.")
        #expect(
            CaptionNotice.actions.message == "No speech found. Captions describe your clicks and shortcuts.")
        #expect(CaptionNotice.noSpeech.message == "No speech found.")
        #expect(
            CaptionNotice.transcriptionUnavailable.message == "Speech transcription isn't available on this Mac.")
        #expect(
            CaptionNotice.modelDownloadFailed.message
                == "The English speech model couldn't be downloaded. Check your connection, then use ⋯ → Redo Captions."
        )
        #expect(CaptionNotice.transcriptionFailed.message == "Couldn't transcribe this recording.")
    }

    @Test func rawAndPartlyRawWithAndWithoutAClaudeReason() {
        #expect(
            CaptionNotice.raw(claude: nil, onDevice: .appleIntelligenceOff).message
                == "Captions are the raw transcript (Apple Intelligence is off).")
        #expect(
            CaptionNotice.raw(claude: .noKey, onDevice: .notSupported).message
                == "Captions are the raw transcript (no API key is saved; this Mac can't run Apple Intelligence).")
        #expect(
            CaptionNotice.partlyRaw(claude: nil, onDevice: .busy).message
                == "Some captions are the raw transcript (Apple Intelligence was busy).")
        #expect(
            CaptionNotice.partlyRaw(claude: .refused, onDevice: .failed).message
                == "Some captions are the raw transcript (Anthropic refused the request; the on-device model couldn't clean them up)."
        )
    }

    static let suffix = " Sent to Claude: transcript text and matching on-screen words."

    @Test func resultMessageWithoutASend() {
        let result = CaptionResult(transcript: nil, cues: [], origin: .onDevice, notice: .cleanedOnDevice)
        #expect(!result.sentToClaude)
        #expect(result.message == "Captions cleaned up on this Mac.")
    }

    @Test func resultMessageAfterClaudeCleanedUpHasNoSuffix() {
        let result = CaptionResult(
            transcript: nil, cues: [], origin: .claude, notice: .cleanedByClaude, sentToClaude: true)
        #expect(result.message == CaptionNotice.cleanedByClaude.message)
    }

    @Test func resultMessageAfterASendThatFellBackSaysSoOnce() {
        let fellBack = CaptionResult(
            transcript: nil, cues: [], origin: .onDevice, notice: .claudeFellBack(.unusable), sentToClaude: true)
        #expect(
            fellBack.message
                == "Claude couldn't clean up the captions (Claude's answer couldn't be used), so this Mac did. Sent to Claude: transcript text and matching on-screen words."
        )
        for notice in [
            CaptionNotice.raw(claude: .unreachable, onDevice: .notReady),
            .partlyRaw(claude: .declined, onDevice: .busy),
        ] {
            let result = CaptionResult(transcript: nil, cues: [], origin: .raw, notice: notice, sentToClaude: true)
            #expect(result.message == notice.message + Self.suffix)
            #expect(result.message.components(separatedBy: "Sent to Claude").count == 2)
        }
    }

    @Test func theCancelledResultIsFixed() {
        let cancelled = CaptionResult.cancelled
        #expect(cancelled.transcript == nil && cancelled.cues.isEmpty && cancelled.origin == .none)
        #expect(cancelled.notice == .transcriptionFailed && !cancelled.sentToClaude)
    }

    @Test func aRequestHasNoCachedTranscriptByDefault() {
        let request = CaptionRequest(
            movie: URL(fileURLWithPath: "/tmp/a.mp4"), capture: CaptureID(), duration: 4, timeline: nil)
        #expect(request.transcript == nil)
    }

    @Test func unavailableCaptionsSayTranscriptionIsUnavailable() async {
        let request = CaptionRequest(
            movie: URL(fileURLWithPath: "/tmp/a.mp4"), capture: CaptureID(), duration: 4, timeline: nil)
        let result = await UnavailableCaptions().prepare(request) { _ in Issue.record("no stage expected") }
        #expect(
            result
                == CaptionResult(transcript: nil, cues: [], origin: .none, notice: .transcriptionUnavailable))
    }

    @Test func unavailableCaptionsReturnTheCancelledResultWhenCancelled() async {
        let request = CaptionRequest(
            movie: URL(fileURLWithPath: "/tmp/a.mp4"), capture: CaptureID(), duration: 4, timeline: nil)
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await UnavailableCaptions().prepare(request) { _ in }
        }
        #expect(await task.value == .cancelled)
    }
}
