import BugeyeCore
import Foundation
import Synchronization

/// The timeline's per-recording files (spec §5.7, contracts N12), under the capture's identity in Application Support:
/// `Edits/<id>.edit.json` (`RecordingEdit`) and `Transcripts/<id>.transcript.json` (`SpeechTranscript`). Not capture
/// files: each is written to `.<name>.tmp` in its folder, then `rename(2)`d over the old one. File work is serialised on
/// one actor, off the main actor (plan P10).
///
/// `markDeleted` wins over late writes (L16): from the call on, every write for that capture is dropped, and both files
/// are removed after any write already running.
public final class EditStore: Sendable {
    public enum SaveOutcome: Hashable, Sendable {
        case written
        /// The capture was deleted; nothing was written.
        case dropped
        /// The errno of the failing call (or the error's code).
        case failed(Int32)
    }

    public let home: String
    private let log: @Sendable (String) -> Void
    private let deleted = Mutex<Set<CaptureID>>([])
    private let pending = Mutex(0)
    private let files = Files()
    private let renameHook = Mutex<(@Sendable (URL) -> Void)?>(nil)

    /// For tests: runs inside a write, after its temp file and before its rename, with the target URL.
    public var beforeRename: (@Sendable (URL) -> Void)? {
        get { renameHook.withLock { $0 } }
        set { renameHook.withLock { $0 = newValue } }
    }

    public init(home: String, log: @escaping @Sendable (String) -> Void = { _ in }) {
        self.home = home
        self.log = log
    }

    public func editURL(for id: CaptureID) -> URL {
        CaptureFolders.applicationSupport(home: home)
            .appendingPathComponent("Edits", isDirectory: true)
            .appendingPathComponent(id.description + ".edit.json")
    }

    public func transcriptURL(for id: CaptureID) -> URL {
        CaptureFolders.applicationSupport(home: home)
            .appendingPathComponent("Transcripts", isDirectory: true)
            .appendingPathComponent(id.description + ".transcript.json")
    }

    // MARK: Reading

    /// The stored document, normalised; nil when missing, unreadable, of another version or of another capture.
    public func loadEdit(_ id: CaptureID) async -> RecordingEdit? {
        guard !isDeleted(id), let data = await files.read(editURL(for: id)),
            let edit = try? JSONDecoder().decode(RecordingEdit.self, from: data),
            edit.version == RecordingEdit.version, edit.capture == id
        else { return nil }
        return edit.normalized()
    }

    /// The cached transcript; nil when missing, unreadable or of another version.
    public func loadTranscript(_ id: CaptureID) async -> SpeechTranscript? {
        guard !isDeleted(id), let data = await files.read(transcriptURL(for: id)),
            let transcript = try? JSONDecoder().decode(SpeechTranscript.self, from: data),
            transcript.version == SpeechTranscript.version
        else { return nil }
        return transcript
    }

    // MARK: Writing

    /// Writes the document; `.dropped` once the capture is deleted. The caller retries a failure (L21).
    public func save(_ edit: RecordingEdit) async -> SaveOutcome {
        let id = edit.capture
        if isDeleted(id) { return .dropped }
        guard let data = try? Self.encoder.encode(edit) else { return .failed(0) }
        begin()
        defer { end() }
        return await files.write(data, to: editURL(for: id), hook: beforeRename) { self.isDeleted(id) }
    }

    /// Caches a transcript; a failure is only logged (`save failed: <errno>`, L21); dropped once the capture is
    /// deleted (L16).
    public func saveTranscript(_ transcript: SpeechTranscript, for id: CaptureID) async {
        guard !isDeleted(id), let data = try? Self.encoder.encode(transcript) else { return }
        begin()
        defer { end() }
        let outcome = await files.write(data, to: transcriptURL(for: id), hook: beforeRename) { self.isDeleted(id) }
        if case .failed(let code) = outcome { log("save failed: \(code)") }
    }

    // MARK: Deleting

    /// Marks the capture deleted at once (every later write is dropped), then removes both files after any write
    /// already running (L13, L16).
    public func markDeleted(_ id: CaptureID) {
        deleted.withLock { _ = $0.insert(id) }
        begin()
        let files = files
        // The finals, and a temp file a crash may have left between write and rename (final review of #39, M4).
        let urls = [editURL(for: id), transcriptURL(for: id)].flatMap { [$0, Files.tempURL(for: $0)] }
        Task.detached {
            await files.remove(urls)
            self.end()
        }
    }

    public func isDeleted(_ id: CaptureID) -> Bool {
        deleted.withLock { $0.contains(id) }
    }

    /// True once every write and deletion started so far is done; false after `limit`. For tests and quitting.
    public func waitForIdle(limit: Duration = .seconds(5)) async -> Bool {
        let deadline = ContinuousClock.now + limit
        while pending.withLock({ $0 }) > 0 {
            guard ContinuousClock.now < deadline else { return false }
            try? await Task.sleep(for: .milliseconds(1))
        }
        return true
    }

    // MARK: Export work folders

    public static let exportFolderPrefix = "Export-"
    public static let staleExportAge: TimeInterval = 24 * 3600

    /// Removes `Export-*` folders in the temp folder modified more than 24 h before `now` (L26). Call off the main
    /// actor.
    public static func removeStaleExportFolders(home: String, now: Date) {
        let temp = CaptureFolders.temp(home: home)
        let manager = FileManager.default
        guard
            let names = try? manager.contentsOfDirectory(atPath: temp.path)
        else { return }
        for name in names where name.hasPrefix(exportFolderPrefix) {
            let url = temp.appendingPathComponent(name, isDirectory: true)
            guard let attributes = try? manager.attributesOfItem(atPath: url.path),
                attributes[.type] as? FileAttributeType == .typeDirectory,
                let modified = attributes[.modificationDate] as? Date,
                now.timeIntervalSince(modified) > staleExportAge
            else { continue }
            try? manager.removeItem(at: url)
        }
    }

    // MARK: Private

    private static let encoder: JSONEncoder = {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        return encoder
    }()

    private func begin() { pending.withLock { $0 += 1 } }
    private func end() { pending.withLock { $0 -= 1 } }
}

/// One file at a time, off the main actor.
private actor Files {
    func read(_ url: URL) -> Data? {
        try? Data(contentsOf: url)
    }

    /// `.<name>.tmp` beside the target, then `rename(2)`. Checks `isDeleted` just before writing.
    static func tempURL(for url: URL) -> URL {
        url.deletingLastPathComponent().appendingPathComponent("." + url.lastPathComponent + ".tmp")
    }

    /// The check and the rename run in this one job, with no suspension between them: a `markDeleted` either comes
    /// first (the write is dropped) or queues its removal behind this write (L16).
    func write(
        _ data: Data, to url: URL, hook: (@Sendable (URL) -> Void)?, isDeleted: @Sendable () -> Bool
    ) -> EditStore.SaveOutcome {
        guard !isDeleted() else { return .dropped }
        let folder = url.deletingLastPathComponent()
        let temp = Self.tempURL(for: url)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try data.write(to: temp)
        } catch {
            try? FileManager.default.removeItem(at: temp)
            return .failed(Self.code(of: error))
        }
        hook?(url)
        guard rename(temp.path, url.path) == 0 else {
            let code = errno
            unlink(temp.path)
            return .failed(code)
        }
        return .written
    }

    func remove(_ urls: [URL]) {
        for url in urls { try? FileManager.default.removeItem(at: url) }
    }

    /// The POSIX errno under a Foundation error; a Cocoa code without one is mapped to the nearest errno (final
    /// review of #39, M1).
    private static func code(of error: any Error) -> Int32 {
        let error = error as NSError
        if let underlying = error.userInfo[NSUnderlyingErrorKey] as? NSError, underlying.domain == NSPOSIXErrorDomain {
            return Int32(truncatingIfNeeded: underlying.code)
        }
        if error.domain == NSPOSIXErrorDomain { return Int32(truncatingIfNeeded: error.code) }
        switch CocoaError.Code(rawValue: error.code) {
        case .fileWriteFileExists: return EEXIST
        case .fileWriteOutOfSpace: return ENOSPC
        case .fileWriteNoPermission, .fileReadNoPermission: return EACCES
        case .fileNoSuchFile, .fileReadNoSuchFile: return ENOENT
        default: return EIO
        }
    }
}
