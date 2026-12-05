import BugeyeTestSupport
import Foundation
import Testing

@testable import BugeyeCore

/// A7 (N22): `move(…, attributesFrom:)` puts another file's preserved attributes on the moved file, then the identity.
@Suite struct CaptureFileWriterAttributesFromTests {
    let dir: TempDirectory
    let dest: URL
    let store = FakeFileMetadataStore()
    let recordingID = "e621e1f8-c36c-495a-93fc-0c247a3e6e5f"

    init() throws {
        dir = try TempDirectory("writer-attributes-from")
        dest = dir.url.appendingPathComponent("dest", isDirectory: true)
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)
    }

    /// The source recording: an identity, provenance, where-froms and a quarantine flag.
    func makeRecording() throws -> URL {
        let url = dir.file("Recording.mp4")
        try Data("movie".utf8).write(to: url)
        try store.setValue(Data(recordingID.utf8), "dev.msenechal.bugeye.id", at: url)
        try store.setValue(Data(#"{"app":"Keynote"}"#.utf8), "dev.msenechal.bugeye.provenance", at: url)
        try store.setValue(Data("plist".utf8), "com.apple.metadata:kMDItemWhereFroms", at: url)
        try store.setValue(Data("q".utf8), "com.apple.quarantine", at: url)
        return url
    }

    /// A fresh export, as AVFoundation leaves it: no attributes.
    func makeExport() throws -> URL {
        let work = dir.url.appendingPathComponent("work", isDirectory: true)
        try FileManager.default.createDirectory(at: work, withIntermediateDirectories: true)
        let url = work.appendingPathComponent("Recording (edited).mp4")
        try Data("edited".utf8).write(to: url)
        return url
    }

    func check(_ url: URL, id: CaptureID) throws {
        #expect(try Data(contentsOf: url) == Data("edited".utf8))
        #expect(
            try store.names(at: url).sorted() == [
                "com.apple.metadata:kMDItemWhereFroms", "dev.msenechal.bugeye.id", "dev.msenechal.bugeye.provenance",
            ])
        #expect(try store.value("dev.msenechal.bugeye.id", at: url) == Data(id.description.utf8))
        #expect(try store.value("dev.msenechal.bugeye.provenance", at: url) == Data(#"{"app":"Keynote"}"#.utf8))
        #expect(try store.value("com.apple.metadata:kMDItemWhereFroms", at: url) == Data("plist".utf8))
    }

    @Test func anExportTakesTheRecordingsPreservedAttributesAndItsOwnIdentity() throws {
        defer { dir.remove() }
        let recording = try makeRecording()
        let id = CaptureID()
        let url = try CaptureFileWriter(metadata: store)
            .move(try makeExport(), into: dest, identity: .new(id), attributesFrom: recording)
        #expect(url.lastPathComponent == "Recording (edited).mp4")
        try check(url, id: id)
        // The recording itself is untouched.
        #expect(try store.value("dev.msenechal.bugeye.id", at: recording) == Data(recordingID.utf8))
        #expect(try store.value("com.apple.quarantine", at: recording) == Data("q".utf8))
    }

    @Test func theSameAcrossVolumes() throws {
        defer { dir.remove() }
        var writer = CaptureFileWriter(metadata: store)
        writer.simulateCrossVolume = true
        let export = try makeExport()
        let id = CaptureID()
        let url = try writer.move(export, into: dest, identity: .new(id), attributesFrom: try makeRecording())
        try check(url, id: id)
        #expect(!FileManager.default.fileExists(atPath: export.path))
    }

    @Test func anAttributeTheMovedFileHasIsReplaced() throws {
        defer { dir.remove() }
        let export = try makeExport()
        try store.setValue(Data("old".utf8), "dev.msenechal.bugeye.provenance", at: export)
        let id = CaptureID()
        let url = try CaptureFileWriter(metadata: store)
            .move(export, into: dest, identity: .new(id), attributesFrom: try makeRecording())
        try check(url, id: id)
    }

    @Test func aFailingMoveLeavesTheSourceAsItWas() throws {
        defer { dir.remove() }
        let export = try makeExport()
        try store.setValue(Data("mine".utf8), "dev.msenechal.bugeye.provenance", at: export)
        var writer = CaptureFileWriter(metadata: store)
        writer.nativeNoReplace = { _, _ in EACCES }
        #expect(throws: CaptureFileWriter.RenameFailed(errno: EACCES)) {
            try writer.move(export, into: dest, identity: .new(CaptureID()), attributesFrom: try makeRecording())
        }
        #expect(try Data(contentsOf: export) == Data("edited".utf8))
        #expect(try store.names(at: export) == ["dev.msenechal.bugeye.provenance"])
        #expect(try store.value("dev.msenechal.bugeye.provenance", at: export) == Data("mine".utf8))
    }

    @Test func withoutAttributesFromNothingChanges() throws {
        defer { dir.remove() }
        let url = try CaptureFileWriter(metadata: store).move(try makeExport(), into: dest)
        #expect(try store.names(at: url) == [])
    }
}
