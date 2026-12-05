import BugeyeCore
import BugeyeFeatures
import BugeyeTestSupport
import Foundation
import RecordingCore
import Testing

@MainActor @Suite struct TimelineDeliveryTests {
    let home: TempDirectory
    let save: URL
    let settings = InMemorySettingsStore()
    let metadata = FakeFileMetadataStore()
    let clipboard = FakeClipboard()
    let notifier = FakeNotifier()
    let bus = CaptureEventBus()
    let decorations: ThumbnailDecorations
    let recorder: CaptureEventRecorder
    let log = LogLines()
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    let sourceID = CaptureID()
    let source: CaptureItem

    init() throws {
        home = try TempDirectory("timeline-delivery")
        save = home.url.appendingPathComponent("Pictures/Bugeye", isDirectory: true)
        try FileManager.default.createDirectory(at: save, withIntermediateDirectories: true)
        decorations = ThumbnailDecorations(bus: bus)
        recorder = CaptureEventRecorder(bus)
        let movie = save.appendingPathComponent("Recording 1.mp4")
        try Data("source".utf8).write(to: movie)
        try metadata.setValue(Data(sourceID.description.utf8), CaptureFileWriter.identityAttribute, at: movie)
        try metadata.setValue(Data("app".utf8), "dev.msenechal.bugeye.provenance", at: movie)
        try metadata.setValue(Data("where".utf8), CaptureFileWriter.whereFromsAttribute, at: movie)
        try metadata.setValue(Data("q".utf8), "com.apple.quarantine", at: movie)
        source = CaptureItem(
            id: sourceID, fileURL: movie, isSaved: true, kind: .recording, createdAt: Date(), pixelsPerPoint: 2,
            duration: 80)
    }

    func delivery(saveFolder: URL? = nil) -> TimelineDelivery {
        let folder = saveFolder ?? save
        let log = log
        let now = now
        return TimelineDelivery(
            ports: TimelineDelivery.Ports(
                fileWriter: CaptureFileWriter(metadata: metadata), bus: bus, decorations: decorations,
                clipboard: clipboard, notifier: notifier, settings: settings, home: home.url.path,
                saveFolder: { folder }, log: { log.append($0) }, now: { now }))
    }

    /// An exporter's output in a fresh work folder.
    func output(_ name: String, sidecar: Bool = false, width: Double = 2880) throws -> ExportOutput {
        let work = CaptureFolders.temp(home: home.url.path).appendingPathComponent("Export-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let file = work.appendingPathComponent(name)
        try Data("export".utf8).write(to: file)
        var srt: URL?
        if sidecar {
            srt = file.deletingPathExtension().appendingPathExtension("srt")
            try Data("1\n".utf8).write(to: srt!)
        }
        return ExportOutput(
            file: file, sidecar: srt, duration: 75.4, pixelSize: Size2D(width: width, height: width * 0.625),
            preview: try PixelBuffer(width: 1, height: 1, fill: RGBA8(red: 1, green: 2, blue: 3)))
    }

    let mp4 = ExportFormat.mp4(captions: .off)
    let gif = ExportFormat.gif(width: .w480, fps: 15, burnCaptions: false)

    @Test func anMP4IsANewCaptureInTheSaveFolderWithTheSourcesProvenance() async throws {
        let out = try output("Recording 1 (edited).mp4")
        let item = try await delivery().deliver(out, format: mp4, source: source, sourcePixelWidth: 2880)
        #expect(item.fileURL == save.appendingPathComponent("Recording 1 (edited).mp4"))
        #expect(item.isSaved)
        #expect(!FileManager.default.fileExists(atPath: out.file.path))
        #expect(item.id != sourceID)
        let identity = try metadata.value(CaptureFileWriter.identityAttribute, at: item.fileURL)
        #expect(identity == Data(item.id.description.utf8))
        #expect(try metadata.value("dev.msenechal.bugeye.provenance", at: item.fileURL) == Data("app".utf8))
        #expect(try metadata.value(CaptureFileWriter.whereFromsAttribute, at: item.fileURL) == Data("where".utf8))
        #expect(try metadata.value("com.apple.quarantine", at: item.fileURL) == nil)
        let sourceIdentity = try metadata.value(CaptureFileWriter.identityAttribute, at: source.fileURL)
        #expect(sourceIdentity == Data(sourceID.description.utf8))
    }

    @Test func createdCarriesTheItemThePreviewAndTheOrigin() async throws {
        let out = try output("Recording 1 (edited).mp4")
        let item = try await delivery().deliver(out, format: mp4, source: source, sourcePixelWidth: 2880)
        #expect(recorder.changes == [.created])
        let event = try #require(recorder.events.first)
        #expect(event.item == item)
        #expect(event.origin == "timeline")
        #expect(event.preview == out.preview)
        #expect(item.kind == .recording)
        #expect(item.createdAt == now)
        #expect(item.duration == 75.4)
        #expect(item.pixelsPerPoint == 2)
        #expect(decorations.decorations(for: item.id) == [.mediaBadge(text: "▶ 01:15")])
    }

    @Test func aGifIsKindGifWithItsBadgeAndScaledPixelsPerPoint() async throws {
        let out = try output("Recording 1.gif", width: 480)
        let item = try await delivery().deliver(out, format: gif, source: source, sourcePixelWidth: 2880)
        #expect(item.kind == .gif)
        #expect(abs(item.pixelsPerPoint - 2 * 480 / 2880) < 1e-12)
        #expect(decorations.decorations(for: item.id) == [.mediaBadge(text: "GIF")])
        #expect(item.fileURL.lastPathComponent == "Recording 1.gif")
    }

    @Test func aClashGetsANumberedName() async throws {
        try Data().write(to: save.appendingPathComponent("Recording 1 (edited).mp4"))
        let item = try await delivery().deliver(
            try output("Recording 1 (edited).mp4"), format: mp4, source: source, sourcePixelWidth: 2880)
        #expect(item.fileURL.lastPathComponent == "Recording 1 (edited) (2).mp4")
    }

    @Test func theSidecarFollowsTheFinalStemAndReplacesAStaleOne() async throws {
        try Data().write(to: save.appendingPathComponent("Recording 1 (edited).mp4"))
        try Data("stale".utf8).write(to: save.appendingPathComponent("Recording 1 (edited) (2).srt"))
        let item = try await delivery().deliver(
            try output("Recording 1 (edited).mp4", sidecar: true), format: .mp4(captions: .sidecar), source: source,
            sourcePixelWidth: 2880)
        let srt = save.appendingPathComponent("Recording 1 (edited) (2).srt")
        #expect(item.fileURL.lastPathComponent == "Recording 1 (edited) (2).mp4")
        #expect(try Data(contentsOf: srt) == Data("1\n".utf8))
        #expect(
            try FileManager.default.contentsOfDirectory(atPath: save.path).filter { $0.hasSuffix(".srt") }.count == 1)
    }

    @Test func saveToFolderOffDeliversToTheTempFolder() async throws {
        settings.setValue(.bool(false), forKey: OutputSettings.Key.saveToFolder)
        let item = try await delivery().deliver(
            try output("Recording 1.gif"), format: gif, source: source, sourcePixelWidth: 2880)
        #expect(!item.isSaved)
        #expect(item.fileURL.deletingLastPathComponent().path == CaptureFolders.temp(home: home.url.path).path)
        #expect(notifier.posts.isEmpty)
    }

    @Test func anUnusableSaveFolderFallsBackToTempWithCapturesNotice() async throws {
        let blocked = home.url.appendingPathComponent("blocked")
        try Data().write(to: blocked)
        let item = try await delivery(saveFolder: blocked).deliver(
            try output("Recording 1.gif"), format: gif, source: source, sourcePixelWidth: 2880)
        #expect(!item.isSaved)
        #expect(
            notifier.posts == [
                FakeNotifier.Post(
                    title: "Couldn't save to folder",
                    body: "~/blocked is unavailable. The capture is kept temporarily; use Save in Quick Access.")
            ])
    }

    @Test func aMissingSaveFolderIsCreated() async throws {
        let missing = home.url.appendingPathComponent("New Folder")
        let item = try await delivery(saveFolder: missing).deliver(
            try output("Recording 1.gif"), format: gif, source: source, sourcePixelWidth: 2880)
        #expect(item.isSaved)
        #expect(item.fileURL.deletingLastPathComponent().path == missing.path)
    }

    @Test func whenTheTempFolderRefusesTooItThrowsTheWritersDescriptionAndPublishesNothing() async throws {
        settings.setValue(.bool(false), forKey: OutputSettings.Key.saveToFolder)
        let out = try output("Recording 1.gif")
        let temp = CaptureFolders.temp(home: home.url.path)
        // A file where the temp folder must be: the work folder is elsewhere.
        let moved = home.url.appendingPathComponent("work.gif")
        try FileManager.default.moveItem(at: out.file, to: moved)
        try FileManager.default.removeItem(at: temp)
        try Data().write(to: temp)
        let relocated = ExportOutput(
            file: moved, sidecar: nil, duration: out.duration, pixelSize: out.pixelSize, preview: nil)
        let failure = await #expect(throws: TimelineDelivery.Failure.self) {
            try await delivery().deliver(relocated, format: gif, source: source, sourcePixelWidth: 2880)
        }
        #expect(failure?.description.isEmpty == false)
        #expect(failure?.description.hasSuffix(".") == true)
        #expect(recorder.events.isEmpty)
        #expect(clipboard.written.isEmpty)
        #expect(FileManager.default.fileExists(atPath: moved.path))
    }

    @Test func theClipboardGetsTheFileWhenAsked() async throws {
        let item = try await delivery().deliver(
            try output("Recording 1.gif"), format: gif, source: source, sourcePixelWidth: 2880)
        #expect(clipboard.written == [ClipboardPayload(fileURL: item.fileURL)])
        settings.setValue(.bool(false), forKey: OutputSettings.Key.copyToClipboard)
        _ = try await delivery().deliver(
            try output("Recording 1.gif"), format: gif, source: source, sourcePixelWidth: 2880)
        #expect(clipboard.written.count == 1)
    }

    @Test func aZeroSourceWidthKeepsTheSourcesScale() async throws {
        let item = try await delivery().deliver(
            try output("Recording 1.gif", width: 480), format: gif, source: source, sourcePixelWidth: 0)
        #expect(item.pixelsPerPoint == 2)
    }

    /// Final review of #39, M2: the writer refuses the save folder (no free name) after A7 put the source's
    /// attributes on the output; the temp folder then gets a new capture with them.
    @Test func aSaveFolderFullOfNamesFallsBackWithTheNewIdentityAndProvenance() async throws {
        try Data().write(to: save.appendingPathComponent("Recording 1.gif"))
        for n in 2...CaptureFileWriter.maxNameAttempts {
            try Data().write(to: save.appendingPathComponent("Recording 1 (\(n)).gif"))
        }
        let item = try await delivery().deliver(
            try output("Recording 1.gif"), format: gif, source: source, sourcePixelWidth: 2880)
        #expect(!item.isSaved)
        #expect(notifier.posts.map(\.title) == ["Couldn't save to folder"])
        #expect(
            try metadata.value(CaptureFileWriter.identityAttribute, at: item.fileURL) == Data(item.id.description.utf8))
        #expect(try metadata.value("dev.msenechal.bugeye.provenance", at: item.fileURL) == Data("app".utf8))
    }

    /// claude-review on #44: a cancel that lands while the file is being moved delivers nothing.
    @Test func aCancelDuringDeliveryLeavesNothing() async throws {
        let out = try output("Recording 1 (edited).mp4", sidecar: true)
        let delivery = delivery()
        let source = source
        let task = Task { @MainActor in
            try await delivery.deliver(out, format: .mp4(captions: .sidecar), source: source, sourcePixelWidth: 2880)
        }
        task.cancel()
        await #expect(throws: TimelineDelivery.Failure.self) { try await task.value }
        #expect(recorder.events.isEmpty)
        #expect(clipboard.written.isEmpty)
        let names = try FileManager.default.contentsOfDirectory(atPath: save.path)
        #expect(names == ["Recording 1.mp4"])
    }

    /// claude-review on #47: a sidecar that can't be moved leaves the old `.srt` in place.
    @Test func aFailedSidecarMoveKeepsTheOldFile() async throws {
        let stale = save.appendingPathComponent("Recording 1 (edited).srt")
        try Data("old".utf8).write(to: stale)
        var out = try output("Recording 1 (edited).mp4", sidecar: true)
        try FileManager.default.removeItem(at: try #require(out.sidecar))
        out.sidecar = out.file.deletingPathExtension().appendingPathExtension("srt")
        _ = try await delivery().deliver(out, format: .mp4(captions: .sidecar), source: source, sourcePixelWidth: 2880)
        #expect(try Data(contentsOf: stale) == Data("old".utf8))
        #expect(log.lines.contains("subtitles not kept"))
    }
}
