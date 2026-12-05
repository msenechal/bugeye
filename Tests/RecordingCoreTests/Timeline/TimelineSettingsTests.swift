import BugeyeCore
import BugeyeTestSupport
import RecordingCore
import Testing

@Suite struct TimelineSettingsTests {
    @Test func keysAreTheSpecs() {
        #expect(TimelineSettings.Key.exportFormat == "timeline.exportFormat")
        #expect(TimelineSettings.Key.captionExport == "timeline.captionExport")
        #expect(TimelineSettings.Key.gifCaptions == "timeline.gifCaptions")
        #expect(TimelineSettings.Key.gifWidth == "recording.gifWidth")
        #expect(TimelineSettings.Key.gifFps == "recording.gifFps")
    }

    @Test func defaults() {
        let settings = TimelineSettings.load(from: InMemorySettingsStore())
        #expect(settings.exportFormat == .mp4)
        #expect(settings.captionExport == .burnedIn)
        #expect(settings.gifCaptions == false)
        #expect(settings.gifWidth == .w480)
        #expect(settings.gifFps == 15)
        #expect(settings == TimelineSettings())
    }

    @Test func invalidValuesFallBackToDefaults() {
        let store = InMemorySettingsStore([
            "timeline.exportFormat": .string("mov"), "timeline.captionExport": .bool(true),
            "timeline.gifCaptions": .string("yes"), "recording.gifWidth": .int(640), "recording.gifFps": .int(30),
        ])
        #expect(TimelineSettings.load(from: store) == TimelineSettings())
    }

    @Test func savedValuesRoundTrip() {
        let store = InMemorySettingsStore()
        let settings = TimelineSettings(
            exportFormat: .gif, captionExport: .sidecar, gifCaptions: true, gifWidth: .original, gifFps: 24)
        settings.save(to: store)
        #expect(store.value(forKey: "timeline.exportFormat") == .string("gif"))
        #expect(store.value(forKey: "timeline.captionExport") == .string("sidecar"))
        #expect(store.value(forKey: "timeline.gifCaptions") == .bool(true))
        #expect(store.value(forKey: "recording.gifWidth") == .int(0))
        #expect(store.value(forKey: "recording.gifFps") == .int(24))
        #expect(TimelineSettings.load(from: store) == settings)
    }

    @Test func gifFormatBurnsCaptionsOnlyWhenAskedAndThereAreSome() {
        let settings = TimelineSettings(gifCaptions: true, gifWidth: .w720, gifFps: 10)
        #expect(settings.gifFormat(hasCaptions: true) == .gif(width: .w720, fps: 10, burnCaptions: true))
        #expect(settings.gifFormat(hasCaptions: false) == .gif(width: .w720, fps: 10, burnCaptions: false))
        #expect(TimelineSettings().gifFormat(hasCaptions: true) == .gif(width: .w480, fps: 15, burnCaptions: false))
    }
}
