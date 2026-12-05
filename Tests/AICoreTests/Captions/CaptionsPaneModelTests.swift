import AICore
import BugeyeCore
import BugeyeTestSupport
import Foundation
import Testing

@MainActor @Suite struct CaptionsPaneModelTests {
    let store = InMemorySettingsStore()

    func model(
        speech: FakeSpeechTranscriber = FakeSpeechTranscriber(),
        onDevice: FakeCaptionCleaner = FakeCaptionCleaner()
    ) -> CaptionsPaneModel {
        CaptionsPaneModel(store: store, speech: speech, onDevice: onDevice, sleep: { _ in })
    }

    @Test func startsFromTheSettings() {
        store.setValue(.string("claude"), forKey: "captions.cleanup")
        store.setValue(.bool(false), forKey: "captions.describeActions")
        let pane = model()
        #expect(pane.engine == .onDevice)  // no consent yet
        #expect(pane.describeActions == false)
        #expect(pane.appleIntelligence == nil && pane.speech == nil)
    }

    @Test func choosingClaudeAsksFirstAndCancelKeepsThisMac() {
        let pane = model()
        pane.choose(.claude)
        #expect(pane.isAskingConsent)
        #expect(pane.engine == .onDevice)
        #expect(store.value(forKey: "captions.cleanup") == nil)
        pane.cancelClaude()
        #expect(!pane.isAskingConsent && pane.engine == .onDevice)
        #expect(store.value(forKey: "captions.claudeAgreed") == nil)
    }

    @Test func useClaudeSetsBothKeys() {
        let pane = model()
        pane.choose(.claude)
        pane.confirmClaude()
        #expect(pane.engine == .claude && !pane.isAskingConsent)
        #expect(store.value(forKey: "captions.cleanup") == .string("claude"))
        #expect(store.value(forKey: "captions.claudeAgreed") == .bool(true))
        pane.choose(.onDevice)
        #expect(store.value(forKey: "captions.cleanup") == .string("onDevice"))
        pane.choose(.claude)  // consent was given once: no second alert
        #expect(!pane.isAskingConsent && pane.engine == .claude)
    }

    @Test func theToggleWritesItsKey() {
        let pane = model()
        pane.setDescribeActions(false)
        #expect(store.value(forKey: "captions.describeActions") == .bool(false) && !pane.describeActions)
    }

    @Test func appleIntelligenceLinesFollowTheOption() async {
        let pane = model(onDevice: FakeCaptionCleaner(availability: .unavailable(.appleIntelligenceOff)))
        await pane.refresh()
        #expect(
            pane.appleIntelligenceLine
                == "Apple Intelligence is off, so captions stay the raw transcript. Turn it on in System Settings → Apple Intelligence & Siri."
        )
        pane.choose(.claude)
        pane.confirmClaude()
        #expect(
            pane.appleIntelligenceLine
                == "Apple Intelligence is off, so captions stay the raw transcript if Claude can't clean them up. Turn it on in System Settings → Apple Intelligence & Siri."
        )
    }

    @Test func speechStatuses() async {
        for (availability, status, message) in [
            (SpeechAvailability.ready, SpeechModelStatus.installed, "Installed"),
            (.needsDownload, .needsDownload, "Not downloaded yet. It downloads the first time captions are made."),
            (.unsupported, .unsupported, "This Mac can't transcribe speech."),
        ] {
            let pane = model(speech: FakeSpeechTranscriber(availability: availability))
            await pane.refresh()
            #expect(pane.speech == status)
            #expect(pane.speech?.message == message)
            #expect(pane.speech?.offersDownload == (availability == .needsDownload))
        }
    }

    @Test func downloadNowShowsProgressThenInstalled() async {
        let gate = FakeGate()
        let speech = FakeSpeechTranscriber(
            availability: .needsDownload, gate: gate, downloadingWhileHeld: .downloading(fraction: 0.425))
        let pane = model(speech: speech)
        let download = Task { await pane.downloadNow() }
        // Download Now's own refresh shows the status; a second refresh here could be superseded by it (the
        // generation check drops the older read) and leave nothing to see.
        while pane.speech == nil { await Task.yield() }
        #expect(pane.speech == .downloading(percent: 42))
        #expect(pane.speech?.message == "Downloading… 42 %")
        gate.open()
        await download.value
        #expect(pane.speech == .installed)
        #expect(speech.downloads == 1)
    }

    @Test func aFailedDownloadOffersDownloadNowAgain() async {
        let speech = FakeSpeechTranscriber(availability: .needsDownload, downloadResult: .failure(.downloadFailed))
        let pane = model(speech: speech)
        await pane.downloadNow()
        #expect(pane.speech == .failed)
        #expect(pane.speech?.message == "Couldn't download it. Check your connection and try again.")
        #expect(pane.speech?.offersDownload == true)
    }

    @Test func thePaneSeesATranscriptionsDownload() async throws {
        let gate = FakeGate()
        let speech = FakeSpeechTranscriber(
            availability: .needsDownload, gate: gate, downloadingWhileHeld: .downloading(fraction: 0.1))
        let transcription = Task {
            try await speech.transcribe(movie: URL(fileURLWithPath: "/r.mov"), vocabulary: []) { _ in }
        }
        while gate.waiting == 0 { await Task.yield() }
        let pane = model(speech: speech)
        await pane.refresh()
        #expect(pane.speech == .downloading(percent: 10))
        gate.open()
        _ = try await transcription.value
    }

    @Test func runRefreshesUntilCancelled() async {
        let speech = FakeSpeechTranscriber(availability: .needsDownload)
        let pane = model(speech: speech)
        let task = Task { await pane.run() }
        while pane.speech == nil { await Task.yield() }
        speech.setAvailability(.ready)
        while pane.speech != .installed { await Task.yield() }
        task.cancel()
        await task.value
        #expect(pane.speech == .installed)
    }

    @Test func percentIsClampedAndUnknownIsZero() {
        #expect(
            SpeechModelStatus(availability: .needsDownload, download: .downloading(fraction: nil))
                == .downloading(percent: 0))
        #expect(
            SpeechModelStatus(availability: .needsDownload, download: .downloading(fraction: 1.7))
                == .downloading(percent: 100))
        #expect(SpeechModelStatus(availability: .ready, download: .failed) == .installed)
    }
}

@MainActor @Suite struct CaptionsPaneDownloadReviewTests {
    /// Final review of #41, M4: the first status after Download Now is the download's, not "Not downloaded yet".
    @Test func downloadNowShowsDownloadingFirst() async {
        let gate = FakeGate()
        let speech = FakeSpeechTranscriber(
            availability: .needsDownload, gate: gate, downloadingWhileHeld: .downloading(fraction: 0.42))
        let pane = CaptionsPaneModel(store: InMemorySettingsStore(), speech: speech, onDevice: FakeCaptionCleaner())
        let download = Task { await pane.downloadNow() }
        while pane.speech == nil { await Task.yield() }
        #expect(pane.speech == .downloading(percent: 42))
        gate.open()
        await download.value
        #expect(pane.speech == .installed)
    }

    /// claude-review of #48: choosing This Mac while the alert asks withdraws the question.
    @Test func choosingThisMacWithdrawsTheQuestion() {
        let pane = CaptionsPaneModel(
            store: InMemorySettingsStore(), speech: FakeSpeechTranscriber(), onDevice: FakeCaptionCleaner())
        pane.choose(.claude)
        pane.choose(.onDevice)
        #expect(!pane.isAskingConsent && pane.engine == .onDevice)
    }
}
