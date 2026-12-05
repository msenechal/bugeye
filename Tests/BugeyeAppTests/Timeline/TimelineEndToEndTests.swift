import AVFoundation
import AppKit
import BugeyeCore
import BugeyeFeatures
import BugeyeTestSupport
import Foundation
import ImageIO
import MacAdapters
import MotionCore
import RecordingCore
import Testing

@testable import BugeyeApp

/// Spec L28: the timeline with the real `Motion()` and `MediaExporter()` on export's synthetic movie, behind its
/// `EncoderProbe` (`Not run: …` on runners that can't encode H.264; `BUGEYE_REQUIRE_ENCODER=1` in the Mac batch).
@MainActor @Suite(.serialized) struct TimelineEndToEndTests {
    struct Rig {
        let dir: TempDirectory
        let save: URL
        let bus: CaptureEventBus
        let metadata: XattrMetadataStore
        let sessions: TimelineSessions
        let item: CaptureItem
    }

    func rig() async throws -> Rig {
        _ = NSApplication.shared
        let dir = try TempDirectory("timeline-e2e")
        let save = dir.url.appendingPathComponent("Saved", isDirectory: true)
        try FileManager.default.createDirectory(at: save, withIntermediateDirectories: true)
        let movie = save.appendingPathComponent("Recording 1.mp4")
        try await SyntheticMovie.write(to: movie, width: 320, height: 200, duration: 2, fps: 30, codec: .h264)
        let bus = CaptureEventBus()
        let metadata = XattrMetadataStore()
        let item = CaptureItem(
            id: CaptureID(), fileURL: movie, isSaved: true, kind: .recording, createdAt: Date(), pixelsPerPoint: 2,
            duration: 2)
        try metadata.setValue(Data(item.id.description.utf8), CaptureFileWriter.identityAttribute, at: movie)
        try metadata.setValue(Data("{\"app\":\"Fixture\"}".utf8), "dev.msenechal.bugeye.provenance", at: movie)
        bus.publish(CaptureEvent(change: .created, item: item, origin: "recording"))
        let settings = InMemorySettingsStore()
        let delivery = TimelineDelivery(
            ports: TimelineDelivery.Ports(
                fileWriter: CaptureFileWriter(metadata: metadata), bus: bus,
                decorations: ThumbnailDecorations(bus: bus), clipboard: FakeClipboard(), notifier: FakeNotifier(),
                settings: settings, home: dir.url.path, saveFolder: { save }))
        let sessions = TimelineSessions(
            ports: TimelinePorts(
                motion: Motion(), captions: FakeCaptionPreparer(), exporter: MediaExporter(),
                movieInfo: AssetMovieInfo(), measurer: CoreTextMeasurer(),
                previewSize: { ExportBudget.previewSize(viewPixels: $0, source: $1) },
                store: EditStore(home: dir.url.path), bus: bus, documentWindows: DocumentWindows(apply: { _ in }),
                delivery: delivery, settings: settings, home: dir.url.path))
        return Rig(dir: dir, save: save, bus: bus, metadata: metadata, sessions: sessions, item: item)
    }

    static func waitForExport(_ sessions: TimelineSessions, suffix: String) async -> Bool {
        for _ in 0..<60_000 {
            if let status = sessions.lastExport, status != "running" { return status.hasSuffix(suffix) }
            try? await Task.sleep(for: .milliseconds(1))
        }
        return false
    }

    @Test(.enabled(EncoderProbe.noH264) { await EncoderProbe.shouldRun(.h264) })
    func anMP4ExportOfATrimWithAZoomIsANewCaptureOfTheTrimsLength() async throws {
        let rig = try await rig()
        defer { rig.dir.remove() }
        let recorder = CaptureEventRecorder(rig.bus)
        await rig.sessions.open(rig.item).value
        let session = try #require(rig.sessions.session(rig.item.id))
        #expect(session.document.geometry.pixelSize == Size2D(width: 320, height: 200))
        session.addZoom(at: 0.2)
        session.movePlayhead(to: 1.5)
        session.setTrimEndAtPlayhead()
        session.export(ExportChoices(format: .mp4, captionExport: .off))
        #expect(await Self.waitForExport(rig.sessions, suffix: ".mp4"), "\(rig.sessions.lastExport ?? "nil")")
        let file = rig.save.appendingPathComponent("Recording 1 (edited).mp4")
        let duration = try await AVURLAsset(url: file).load(.duration).seconds
        #expect(abs(duration - 1.5) <= 1.0 / 30 + 1e-6)
        let identity = try rig.metadata.value(CaptureFileWriter.identityAttribute, at: file)
        #expect(identity != nil && identity != Data(rig.item.id.description.utf8))
        #expect(
            try rig.metadata.value("dev.msenechal.bugeye.provenance", at: file) == Data("{\"app\":\"Fixture\"}".utf8))
        // `created` names the same new capture (final review of #53, 5); the zoom itself is checked in Mac batch 4.2.
        let created = try #require(recorder.events.last { $0.change == .created && $0.origin == "timeline" })
        #expect(identity == Data(created.item.id.description.utf8))
        #expect(created.item.kind == .recording)
        #expect(created.item.fileURL.lastPathComponent == "Recording 1 (edited).mp4")
        session.windowDidClose()
        await rig.sessions.finish()
    }

    @Test(.enabled(EncoderProbe.noH264) { await EncoderProbe.shouldRun(.h264) })
    func quickAccessExportGifIsTheWholeRecordingAsANewCapture() async throws {
        let rig = try await rig()
        defer { rig.dir.remove() }
        let recorder = CaptureEventRecorder(rig.bus)
        await rig.sessions.quickGif.perform(rig.item).value
        #expect(rig.sessions.lastExport == "Recording 1.gif")
        let file = rig.save.appendingPathComponent("Recording 1.gif")
        let source = try #require(CGImageSourceCreateWithURL(file as CFURL, nil))
        #expect(CGImageSourceGetCount(source) == 30)
        // 480 px is the default width; a 320 px source is never upscaled (final review of #53, 6).
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        #expect(properties?[kCGImagePropertyPixelWidth] as? Int == 320)
        let created = try #require(recorder.events.last { $0.change == .created && $0.origin == "timeline" })
        #expect(created.item.kind == .gif)
        let identity = try rig.metadata.value(CaptureFileWriter.identityAttribute, at: file)
        #expect(identity == Data(created.item.id.description.utf8))
        #expect(identity != Data(rig.item.id.description.utf8))
        #expect(!FileManager.default.fileExists(atPath: rig.sessions.ports.store.editURL(for: rig.item.id).path))
    }
}
