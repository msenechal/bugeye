import AICore
import BugeyeCore
import BugeyeFeatures
import BugeyeTestSupport
import Testing

@Suite struct CaptionSettingsTests {
    @Test func defaults() {
        let settings = CaptionSettings.load(from: InMemorySettingsStore())
        #expect(settings == CaptionSettings(cleanup: .onDevice, describeActions: true, claudeAgreed: false))
        #expect(settings.engine == .onDevice)
        #expect(CaptionSettings.Key.cleanup == "captions.cleanup")
        #expect(CaptionSettings.Key.describeActions == "captions.describeActions")
        #expect(CaptionSettings.Key.claudeAgreed == "captions.claudeAgreed")
    }

    @Test func invalidValuesFallBackToDefaults() {
        let store = InMemorySettingsStore([
            "captions.cleanup": .string("gpt"), "captions.describeActions": .string("no"),
            "captions.claudeAgreed": .int(1),
        ])
        #expect(CaptionSettings.load(from: store) == CaptionSettings())
    }

    @Test func claudeNeedsConsent() {
        let store = InMemorySettingsStore(["captions.cleanup": .string("claude")])
        #expect(CaptionSettings.load(from: store).cleanup == .claude)
        #expect(CaptionSettings.load(from: store).engine == .onDevice)
        store.setValue(.bool(true), forKey: "captions.claudeAgreed")
        #expect(CaptionSettings.load(from: store).engine == .claude)
    }

    @Test func storedValuesAreRead() {
        let store = InMemorySettingsStore(["captions.describeActions": .bool(false)])
        #expect(CaptionSettings.load(from: store).describeActions == false)
    }

    @Test func theModuleRegistersThePaneAfterRecording() {
        let module = CaptionsModule()
        #expect(module.id == "captions")
        #expect(module.settingsSection() == SettingsSectionSpec(id: "captions", title: "Captions", order: 35))
        #expect(module.menuItems().isEmpty && module.hotkeys().isEmpty && module.quickAccessActions().isEmpty)
    }
}

@Suite struct CaptionStringsTests {
    @Test func paneStrings() {
        #expect(CaptionStrings.pickerLabel == "Clean up captions with")
        #expect(CaptionStrings.onDeviceOption == "This Mac")
        #expect(CaptionStrings.onDeviceNote == "Uses Apple Intelligence on this Mac. Nothing leaves your Mac.")
        #expect(CaptionStrings.claudeOption == "Claude")
        #expect(
            CaptionStrings.claudeNote
                == "Sends the transcript text, and on-screen words that match it, to Claude after removing anything that looks like a secret. Audio and video never leave your Mac. Uses the key in the AI pane; without it, offline, or if Claude declines, this Mac cleans them up instead."
        )
        #expect(CaptionStrings.speechLabel == "English speech model")
        #expect(CaptionStrings.speechInstalled == "Installed")
        #expect(
            CaptionStrings.speechNeedsDownload == "Not downloaded yet. It downloads the first time captions are made.")
        #expect(CaptionStrings.downloadNow == "Download Now")
        #expect(CaptionStrings.speechDownloading(percent: 42) == "Downloading… 42 %")
        #expect(CaptionStrings.speechDownloadFailed == "Couldn't download it. Check your connection and try again.")
        #expect(CaptionStrings.speechUnsupported == "This Mac can't transcribe speech.")
        #expect(
            CaptionStrings.describeActionsToggle == "Describe clicks and shortcuts when a recording has no speech")
    }

    @Test func alertStrings() {
        #expect(CaptionStrings.alertTitle == "Clean up captions with Claude?")
        #expect(
            CaptionStrings.alertBody
                == "When you open a recording in the timeline, Bugeye will send its transcript text, and on-screen words that match it, to Claude. It removes anything that looks like a secret first. Audio and video never leave your Mac."
        )
        #expect(CaptionStrings.alertConfirm == "Use Claude")
        #expect(CaptionStrings.alertCancel == "Cancel")
    }

    @Test func appleIntelligenceLinesForThisMac() {
        #expect(AppleIntelligenceStatus.ready.message(for: .onDevice) == "Apple Intelligence is ready.")
        #expect(
            AppleIntelligenceStatus.off.message(for: .onDevice)
                == "Apple Intelligence is off, so captions stay the raw transcript. Turn it on in System Settings → Apple Intelligence & Siri."
        )
        #expect(
            AppleIntelligenceStatus.notSupported.message(for: .onDevice)
                == "This Mac can't run Apple Intelligence, so captions stay the raw transcript.")
        #expect(
            AppleIntelligenceStatus.notReady.message(for: .onDevice)
                == "Apple Intelligence is still getting ready; until then captions stay the raw transcript.")
    }

    @Test func appleIntelligenceLinesForClaude() {
        #expect(AppleIntelligenceStatus.ready.message(for: .claude) == "Apple Intelligence is ready.")
        #expect(
            AppleIntelligenceStatus.off.message(for: .claude)
                == "Apple Intelligence is off, so captions stay the raw transcript if Claude can't clean them up. Turn it on in System Settings → Apple Intelligence & Siri."
        )
        #expect(
            AppleIntelligenceStatus.notSupported.message(for: .claude)
                == "This Mac can't run Apple Intelligence, so captions stay the raw transcript if Claude can't clean them up."
        )
        #expect(
            AppleIntelligenceStatus.notReady.message(for: .claude)
                == "Apple Intelligence is still getting ready; until then captions stay the raw transcript if Claude can't clean them up."
        )
    }

    @Test func statusFromAvailability() {
        #expect(AppleIntelligenceStatus(.ready) == .ready)
        #expect(AppleIntelligenceStatus(.unavailable(.appleIntelligenceOff)) == .off)
        #expect(AppleIntelligenceStatus(.unavailable(.notSupported)) == .notSupported)
        #expect(AppleIntelligenceStatus(.unavailable(.notReady)) == .notReady)
    }
}
