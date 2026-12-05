import BugeyeCore
import BugeyeTestSupport
import Foundation
import RecordingCore
import Synchronization
import Testing

/// Log lines, thread-safe.
final class LogLines: Sendable {
    private let state = Mutex<[String]>([])
    var lines: [String] { state.withLock { $0 } }
    func append(_ line: String) { state.withLock { $0.append(line) } }
}

@Suite struct EditStoreTests {
    let home: TempDirectory
    let log = LogLines()
    let store: EditStore

    init() throws {
        home = try TempDirectory("edit-store")
        let log = log
        store = EditStore(home: home.url.path, log: { log.append($0) })
    }

    var support: URL { CaptureFolders.applicationSupport(home: home.url.path) }

    func transcript() -> SpeechTranscript {
        SpeechTranscript(words: [SpokenWord(text: "Hello", range: MediaRange(start: 0.5, end: 0.9))])
    }

    @Test func pathsAreUnderApplicationSupport() {
        let id = CaptureID()
        #expect(store.editURL(for: id) == support.appendingPathComponent("Edits/\(id.description).edit.json"))
        #expect(
            store.transcriptURL(for: id)
                == support.appendingPathComponent("Transcripts/\(id.description).transcript.json"))
    }

    @Test func anEditRoundTripsNormalised() async throws {
        var edit = timelineDocument()
        edit.zoom = [zoom(5, 9)]
        edit.captions = [cue(1, 3, "  Hi  there ")]
        #expect(await store.save(edit) == .written)
        #expect(await store.loadEdit(edit.capture) == edit.normalized())
    }

    @Test func theFileIsJSONWithSortedKeysAndNoTempIsLeft() async throws {
        let edit = timelineDocument()
        _ = await store.save(edit)
        let folder = support.appendingPathComponent("Edits")
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(names == ["\(edit.capture.description).edit.json"])
        let text = try String(contentsOf: store.editURL(for: edit.capture), encoding: .utf8)
        let captionsKey = try #require(text.range(of: "\"captionOrigin\""))
        let zoomKey = try #require(text.range(of: "\"zoom\""))
        #expect(captionsKey.lowerBound < zoomKey.lowerBound)
    }

    @Test func aSecondSaveReplacesTheFirst() async throws {
        var edit = timelineDocument()
        _ = await store.save(edit)
        edit.trim = MediaRange(start: 1, end: 2)
        _ = await store.save(edit)
        #expect(await store.loadEdit(edit.capture)?.trim == MediaRange(start: 1, end: 2))
    }

    @Test func anUnknownVersionOrDamagedFileIsIgnored() async throws {
        var edit = timelineDocument()
        _ = await store.save(edit)
        edit.version = 2
        let data = try JSONEncoder().encode(edit)
        try data.write(to: store.editURL(for: edit.capture))
        #expect(await store.loadEdit(edit.capture) == nil)
        try Data("{not json".utf8).write(to: store.editURL(for: edit.capture))
        #expect(await store.loadEdit(edit.capture) == nil)
        #expect(await store.loadEdit(CaptureID()) == nil)
    }

    @Test func anEditOfAnotherCaptureIsIgnored() async throws {
        let edit = timelineDocument()
        _ = await store.save(edit)
        let other = CaptureID()
        try FileManager.default.copyItem(at: store.editURL(for: edit.capture), to: store.editURL(for: other))
        #expect(await store.loadEdit(other) == nil)
    }

    @Test func aTranscriptRoundTrips() async throws {
        let id = CaptureID()
        await store.saveTranscript(transcript(), for: id)
        #expect(await store.loadTranscript(id) == transcript())
        var future = transcript()
        future.version = 9
        try JSONEncoder().encode(future).write(to: store.transcriptURL(for: id))
        #expect(await store.loadTranscript(id) == nil)
    }

    @Test func deletedRemovesBothFiles() async throws {
        let edit = timelineDocument()
        _ = await store.save(edit)
        await store.saveTranscript(transcript(), for: edit.capture)
        store.markDeleted(edit.capture)
        #expect(await store.waitForIdle())
        #expect(!FileManager.default.fileExists(atPath: store.editURL(for: edit.capture).path))
        #expect(!FileManager.default.fileExists(atPath: store.transcriptURL(for: edit.capture).path))
        #expect(store.isDeleted(edit.capture))
    }

    @Test func writesAfterDeletedAreDropped() async throws {
        let edit = timelineDocument()
        store.markDeleted(edit.capture)
        #expect(await store.save(edit) == .dropped)
        await store.saveTranscript(transcript(), for: edit.capture)
        #expect(await store.waitForIdle())
        #expect(!FileManager.default.fileExists(atPath: store.editURL(for: edit.capture).path))
        #expect(!FileManager.default.fileExists(atPath: store.transcriptURL(for: edit.capture).path))
    }

    @Test func manyConcurrentSavesOfOneCaptureLeaveOneValidFile() async throws {
        let edit = timelineDocument()
        let store = store
        await withTaskGroup(of: Void.self) { group in
            for index in 0..<40 {
                group.addTask {
                    var copy = edit
                    copy.trim = MediaRange(start: Double(index), end: Double(index) + 5)
                    _ = await store.save(copy)
                }
            }
        }
        let loaded = await store.loadEdit(edit.capture)
        #expect(loaded != nil)
        let names = try FileManager.default.contentsOfDirectory(atPath: support.appendingPathComponent("Edits").path)
        #expect(names.count == 1)
    }

    @Test func aFailingSaveIsReportedWithItsErrno() async throws {
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        try Data().write(to: support.appendingPathComponent("Edits"))
        let edit = timelineDocument()
        guard case .failed(let code) = await store.save(edit) else {
            Issue.record("expected a failure")
            return
        }
        #expect(code != 0)
        try FileManager.default.removeItem(at: support.appendingPathComponent("Edits"))
        #expect(await store.save(edit) == .written)
    }

    @Test func aFailingTranscriptWriteIsLoggedOnly() async throws {
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        try Data().write(to: support.appendingPathComponent("Transcripts"))
        await store.saveTranscript(transcript(), for: CaptureID())
        #expect(log.lines.count == 1)
        #expect(log.lines.first?.hasPrefix("save failed: ") == true)
    }

    @Test func staleExportFoldersAreRemovedAndFreshOnesKept() throws {
        let temp = CaptureFolders.temp(home: home.url.path)
        let stale = temp.appendingPathComponent("Export-OLD")
        let fresh = temp.appendingPathComponent("Export-NEW")
        let other = temp.appendingPathComponent("Other-OLD")
        let file = temp.appendingPathComponent("Export-file")
        for folder in [stale, fresh, other] {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        }
        try Data().write(to: file)
        let now = Date()
        let old = now.addingTimeInterval(-25 * 3600)
        for url in [stale, other, file] {
            try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: url.path)
        }
        try FileManager.default.setAttributes(
            [.modificationDate: now.addingTimeInterval(-23 * 3600)], ofItemAtPath: fresh.path)
        EditStore.removeStaleExportFolders(home: home.url.path, now: now)
        #expect(!FileManager.default.fileExists(atPath: stale.path))
        #expect(FileManager.default.fileExists(atPath: fresh.path))
        #expect(FileManager.default.fileExists(atPath: other.path))
        #expect(FileManager.default.fileExists(atPath: file.path))
    }

    @Test func removingStaleFoldersWithoutATempFolderDoesNothing() {
        EditStore.removeStaleExportFolders(home: home.url.path, now: Date())
        #expect(!FileManager.default.fileExists(atPath: CaptureFolders.temp(home: home.url.path).path))
    }
}

/// Final review of #39: L16 with a write in flight when `deleted` arrives.
@Suite struct EditStoreDeletionRaceTests {
    @Test func aWriteInFlightWhenDeletedLeavesNoFile() async throws {
        let home = try TempDirectory("edit-store-race")
        let store = EditStore(home: home.url.path)
        let edit = timelineDocument()
        let transcript = SpeechTranscript(words: [SpokenWord(text: "Hi", range: MediaRange(start: 0, end: 1))])
        store.beforeRename = { (url: URL) in
            // Deleted while this write is between its temp file and its rename.
            if url.lastPathComponent.hasSuffix(".edit.json") { store.markDeleted(edit.capture) }
        }
        _ = await store.save(edit)
        await store.saveTranscript(transcript, for: edit.capture)
        #expect(await store.waitForIdle())
        let support = CaptureFolders.applicationSupport(home: home.url.path)
        for folder in ["Edits", "Transcripts"] {
            let names =
                (try? FileManager.default.contentsOfDirectory(
                    atPath: support.appendingPathComponent(folder).path)) ?? []
            #expect(names.isEmpty, "\(folder): \(names)")
        }
    }

    @Test func concurrentWritesAndADeleteLeaveNoFile() async throws {
        for _ in 0..<100 {
            let home = try TempDirectory("edit-store-race")
            let store = EditStore(home: home.url.path)
            let edit = timelineDocument()
            let transcript = SpeechTranscript(words: [])
            let save = Task.detached { _ = await store.save(edit) }
            let cache = Task.detached { await store.saveTranscript(transcript, for: edit.capture) }
            await Task.yield()
            store.markDeleted(edit.capture)
            await save.value
            await cache.value
            #expect(await store.waitForIdle())
            #expect(!FileManager.default.fileExists(atPath: store.editURL(for: edit.capture).path))
            #expect(!FileManager.default.fileExists(atPath: store.transcriptURL(for: edit.capture).path))
        }
    }

    @Test func aDeletedCaptureReadsAsNone() async throws {
        let home = try TempDirectory("edit-store-race")
        let store = EditStore(home: home.url.path)
        let edit = timelineDocument()
        _ = await store.save(edit)
        store.markDeleted(edit.capture)
        #expect(await store.loadEdit(edit.capture) == nil)
    }

    @Test func aFailingSaveReportsAnErrno() async throws {
        let home = try TempDirectory("edit-store-race")
        let store = EditStore(home: home.url.path)
        let support = CaptureFolders.applicationSupport(home: home.url.path)
        try FileManager.default.createDirectory(at: support, withIntermediateDirectories: true)
        try Data().write(to: support.appendingPathComponent("Edits"))
        let outcome = await store.save(timelineDocument())
        #expect(outcome == .failed(EEXIST) || outcome == .failed(ENOTDIR))
    }
}
