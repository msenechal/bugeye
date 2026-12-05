import BugeyeTestSupport
import Foundation
import MacAdapters
import Testing

@testable import BugeyeCore

/// Wave 2 contracts A7 (N22) on real extended attributes: an export moved with `attributesFrom` its recording keeps the
/// recording's preserved attributes, not its quarantine flag, and gets its own identity, on one volume and across.
@Suite struct CaptureFileWriterXattrTests {
    let store = XattrMetadataStore()
    let recordingID = "e621e1f8-c36c-495a-93fc-0c247a3e6e5f"

    func run(crossVolume: Bool) throws {
        let dir = try TempDirectory("writer-xattr")
        defer { dir.remove() }
        let recording = dir.file("Recording.mp4")
        try Data("movie".utf8).write(to: recording)
        try store.setValue(Data(recordingID.utf8), CaptureFileWriter.identityAttribute, at: recording)
        try store.setValue(Data(#"{"app":"Keynote"}"#.utf8), "dev.msenechal.bugeye.provenance", at: recording)
        let plist = try PropertyListSerialization.data(
            fromPropertyList: ["https://example.com/page"], format: .binary, options: 0)
        try store.setValue(plist, CaptureFileWriter.whereFromsAttribute, at: recording)
        try store.setValue(Data("0081;00000000;Safari;".utf8), "com.apple.quarantine", at: recording)

        let export = dir.file("Recording (edited).mp4")
        try Data("edited".utf8).write(to: export)
        let dest = dir.url.appendingPathComponent("dest", isDirectory: true)
        try FileManager.default.createDirectory(at: dest, withIntermediateDirectories: true)

        var writer = CaptureFileWriter(metadata: store)
        writer.simulateCrossVolume = crossVolume
        let id = CaptureID()
        let url = try writer.move(export, into: dest, identity: .new(id), attributesFrom: recording)

        #expect(try Data(contentsOf: url) == Data("edited".utf8))
        #expect(try store.value(CaptureFileWriter.identityAttribute, at: url) == Data(id.description.utf8))
        #expect(try store.value("dev.msenechal.bugeye.provenance", at: url) == Data(#"{"app":"Keynote"}"#.utf8))
        #expect(try store.value(CaptureFileWriter.whereFromsAttribute, at: url) == plist)
        #expect(try store.value("com.apple.quarantine", at: url) == nil)
        #expect(try store.value(CaptureFileWriter.identityAttribute, at: recording) == Data(recordingID.utf8))
    }

    @Test func onOneVolume() throws { try run(crossVolume: false) }
    @Test func acrossVolumes() throws { try run(crossVolume: true) }

    /// Final review I2: a failing move gives the source back exactly the attributes it had, on real xattrs.
    @Test func onFailureTheSourceIsRestored() throws {
        let dir = try TempDirectory("writer-xattr-restore")
        defer { dir.remove() }
        let recording = dir.file("Recording.mp4")
        try Data("movie".utf8).write(to: recording)
        try store.setValue(Data(recordingID.utf8), CaptureFileWriter.identityAttribute, at: recording)
        try store.setValue(Data(#"{"app":"Keynote"}"#.utf8), "dev.msenechal.bugeye.provenance", at: recording)
        try store.setValue(Data("plist".utf8), CaptureFileWriter.whereFromsAttribute, at: recording)

        let export = dir.file("Recording (edited).mp4")
        try Data("edited".utf8).write(to: export)
        try store.setValue(Data("mine".utf8), "dev.msenechal.bugeye.provenance", at: export)
        let before = try store.names(at: export).filter(CaptureFileWriter.isPreserved)

        var writer = CaptureFileWriter(metadata: store)
        writer.nativeNoReplace = { _, _ in EACCES }
        #expect(throws: CaptureFileWriter.RenameFailed(errno: EACCES)) {
            try writer.move(
                export, into: dir.url.appendingPathComponent("dest"), identity: .new(CaptureID()),
                attributesFrom: recording)
        }
        #expect(try Data(contentsOf: export) == Data("edited".utf8))
        #expect(try store.names(at: export).filter(CaptureFileWriter.isPreserved) == before)
        #expect(try store.value("dev.msenechal.bugeye.provenance", at: export) == Data("mine".utf8))
        #expect(try store.value(CaptureFileWriter.identityAttribute, at: export) == nil)
        #expect(try store.value(CaptureFileWriter.whereFromsAttribute, at: export) == nil)
    }
}
