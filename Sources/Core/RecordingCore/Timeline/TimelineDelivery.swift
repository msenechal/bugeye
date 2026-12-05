import BugeyeCore
import BugeyeFeatures
import Foundation

/// Delivers an export as a new capture (spec §5.6, L5, L6, L17), as Wave 1's `RecordingDelivery` does a take, in
/// order: the file moved into the save folder (or the temp folder when "Save to folder" is off or the folder is
/// unusable, with Capture's notice) under a **new** `CaptureID` with the source recording's preserved attributes
/// (contracts A7: never `.keep`, which would give it the source's id); the `.srt` beside it with the same final stem;
/// the file reference on the clipboard if asked; the badge; `created` on the bus. File work runs off the main actor.
@MainActor
public final class TimelineDelivery {
    public struct Ports {
        public var fileWriter: CaptureFileWriter
        public var bus: CaptureEventBus
        public var decorations: ThumbnailDecorations
        public var clipboard: any ClipboardWriter
        public var notifier: any Notifier
        public var settings: any SettingsStore
        public var home: String
        /// The General pane's folder, read at delivery.
        public var saveFolder: @MainActor () -> URL
        /// A failure that has no notice (a log line, with no path and no content).
        public var log: @MainActor (String) -> Void
        public var now: @MainActor () -> Date

        public init(
            fileWriter: CaptureFileWriter, bus: CaptureEventBus, decorations: ThumbnailDecorations,
            clipboard: any ClipboardWriter, notifier: any Notifier, settings: any SettingsStore, home: String,
            saveFolder: @escaping @MainActor () -> URL, log: @escaping @MainActor (String) -> Void = { _ in },
            now: @escaping @MainActor () -> Date = { Date() }
        ) {
            self.fileWriter = fileWriter
            self.bus = bus
            self.decorations = decorations
            self.clipboard = clipboard
            self.notifier = notifier
            self.settings = settings
            self.home = home
            self.saveFolder = saveFolder
            self.log = log
            self.now = now
        }
    }

    /// Even the temp folder refused the file: the window shows `Couldn't export` / `description`.
    public struct Failure: Error, Hashable, Sendable {
        public let description: String
        /// The task was cancelled while the file was being moved: nothing was delivered and no alert is due.
        public let isCancelled: Bool
        public init(description: String, isCancelled: Bool = false) {
            self.description = description
            self.isCancelled = isCancelled
        }
    }

    private let ports: Ports

    public init(ports: Ports) {
        self.ports = ports
    }

    /// The delivered item. `sourcePixelWidth` is the source video's width, for the export's `pixelsPerPoint`.
    public func deliver(
        _ output: ExportOutput, format: ExportFormat, source: CaptureItem, sourcePixelWidth: Double
    ) async throws(Failure) -> CaptureItem {
        let settings = OutputSettings.load(from: ports.settings)
        let id = CaptureID()
        let writer = ports.fileWriter
        let saveFolder = ports.saveFolder()
        let temp = CaptureFolders.temp(home: ports.home)
        let file = output.file
        let name = file.lastPathComponent
        let attributes = source.fileURL

        let placed: Result<(url: URL, saved: Bool, folderFailed: Bool), Failure> = await Task.detached {
            func place(_ folder: URL) throws -> URL {
                try SaveFolder.ensureExists(at: folder)
                return try writer.move(file, into: folder, named: name, identity: .new(id), attributesFrom: attributes)
            }
            if settings.saveToFolder, let url = try? place(saveFolder) { return .success((url, true, false)) }
            do {
                return .success((try place(temp), false, settings.saveToFolder))
            } catch {
                return .failure(Failure(description: RecordingStrings.sentence(error.localizedDescription)))
            }
        }.value
        let destination: (url: URL, saved: Bool, folderFailed: Bool)
        switch placed {
        case .success(let value): destination = value
        case .failure(let failure): throw failure
        }
        // A cancel that landed during the move delivers nothing (§5.5, §5.9; claude-review on #44).
        if Task.isCancelled {
            let placedURL = destination.url
            let sidecar = output.sidecar
            await Task.detached {
                try? FileManager.default.removeItem(at: placedURL)
                if let sidecar { try? FileManager.default.removeItem(at: sidecar) }
            }.value
            throw Failure(description: "", isCancelled: true)
        }

        if destination.folderFailed {
            ports.notifier.post(
                title: OutputStrings.folderUnavailableTitle,
                body: OutputStrings.folderUnavailableBody(
                    path: RecordingStrings.homeRelative(saveFolder.path, home: ports.home)))
        }
        if let sidecar = output.sidecar {
            let target = destination.url.deletingPathExtension().appendingPathExtension("srt")
            let moved = await Task.detached { Self.placeSidecar(sidecar, at: target) }.value
            if !moved { ports.log("subtitles not kept") }
        }
        if settings.copyToClipboard {
            do {
                try ports.clipboard.write(ClipboardPayload(fileURL: destination.url))
            } catch {
                ports.log("clipboard failed")
            }
        }

        let kind: CaptureKind
        let badge: String
        switch format {
        case .mp4:
            kind = .recording
            badge = "▶ " + MediaTime.text(seconds: output.duration)
        case .gif:
            kind = .gif
            badge = "GIF"
        }
        let scale =
            sourcePixelWidth > 0 && output.pixelSize.width > 0
            ? source.pixelsPerPoint * output.pixelSize.width / sourcePixelWidth : source.pixelsPerPoint
        let item = CaptureItem(
            id: id, fileURL: destination.url, isSaved: destination.saved, kind: kind, createdAt: ports.now(),
            pixelsPerPoint: scale, duration: output.duration)
        ports.decorations.set([.mediaBadge(text: badge)], for: id, from: TimelineModule.origin)
        ports.bus.publish(
            CaptureEvent(change: .created, item: item, preview: output.preview, origin: TimelineModule.origin))
        return item
    }

    /// Puts the `.srt` at `target`, replacing a stale file of that name (L6) in one step, so a failed move leaves the
    /// old file (claude-review on #47): `rename(2)` on the same volume; across volumes a copy to a temp name beside
    /// the target, then `rename(2)`.
    nonisolated static func placeSidecar(_ sidecar: URL, at target: URL) -> Bool {
        if rename(sidecar.path, target.path) == 0 { return true }
        guard errno == EXDEV else { return false }
        let temp = target.deletingLastPathComponent().appendingPathComponent("." + target.lastPathComponent + ".tmp")
        try? FileManager.default.removeItem(at: temp)
        guard (try? FileManager.default.copyItem(at: sidecar, to: temp)) != nil else { return false }
        guard rename(temp.path, target.path) == 0 else {
            try? FileManager.default.removeItem(at: temp)
            return false
        }
        try? FileManager.default.removeItem(at: sidecar)
        return true
    }
}
