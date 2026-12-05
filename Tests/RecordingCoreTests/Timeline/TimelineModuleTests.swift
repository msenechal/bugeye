import BugeyeCore
import BugeyeFeatures
import Foundation
import RecordingCore
import Testing

@Suite struct TimelineModuleTests {
    @Test func identity() {
        #expect(TimelineModule().id == "timeline")
        #expect(TimelineModule.origin == "timeline")
    }

    @Test func registersEditAndExportGifForRecordings() {
        let actions = TimelineModule().quickAccessActions()
        #expect(
            actions == [
                QuickAccessActionSpec(
                    id: "timeline.edit", title: "Edit", order: 0, placement: .primary, kinds: [.recording]),
                QuickAccessActionSpec(
                    id: "timeline.exportGif", title: "Export GIF…", order: 850, placement: .menu, kinds: [.recording]),
            ])
        #expect(TimelineModule.editActionID == "timeline.edit")
        #expect(TimelineModule.exportGifActionID == "timeline.exportGif")
    }

    @Test func registersNothingElse() {
        let module = TimelineModule()
        #expect(module.menuItems().isEmpty)
        #expect(module.hotkeys().isEmpty)
        #expect(module.settingsSection() == nil)
        #expect(module.mainMenuItems().isEmpty)
    }
}

@Suite struct ExportNamingTests {
    let source = URL(fileURLWithPath: "/tmp/Recording 2026-12-05 at 10.03.12.mp4")

    @Test func mp4AddsEdited() {
        #expect(
            ExportNaming.stem(for: source, format: .mp4(captions: .off)) == "Recording 2026-12-05 at 10.03.12 (edited)")
    }

    @Test func mp4DoesNotAddASecondEdited() {
        let edited = URL(fileURLWithPath: "/tmp/Recording 2026-12-05 at 10.03.12 (edited).mp4")
        #expect(
            ExportNaming.stem(for: edited, format: .mp4(captions: .burnedIn))
                == "Recording 2026-12-05 at 10.03.12 (edited)")
    }

    @Test func gifKeepsTheStem() {
        #expect(
            ExportNaming.stem(for: source, format: .gif(width: .w480, fps: 15, burnCaptions: false))
                == "Recording 2026-12-05 at 10.03.12")
    }

    @Test func aMovSourceLosesItsExtension() {
        let mov = URL(fileURLWithPath: "/tmp/Recording.mov")
        #expect(ExportNaming.stem(for: mov, format: .mp4(captions: .sidecar)) == "Recording (edited)")
    }
}
