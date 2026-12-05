import BugeyeCore
import BugeyeTestSupport
import Foundation
import RecordingCore
import Testing

@Suite struct TimelineDebugParsingTests {
    @Test func setSplitsAtTheFirstBrace() {
        let parsed = TimelineDebugParsing.set("Recording 2026-12-05 at 10.03.12.mp4 {\"a\":{\"b\":1}}")
        #expect(parsed?.fileName == "Recording 2026-12-05 at 10.03.12.mp4")
        #expect(parsed?.json == "{\"a\":{\"b\":1}}")
        #expect(TimelineDebugParsing.set("no json") == nil)
        #expect(TimelineDebugParsing.set(" {}") == nil)
    }

    @Test func exportTakesTheLastWordAsTheMode() {
        let parsed = TimelineDebugParsing.export("Recording 1 (edited).mp4 gif-original-24-captions")
        #expect(parsed?.fileName == "Recording 1 (edited).mp4")
        #expect(parsed?.choices == ExportChoices(format: .gif, gifWidth: .original, gifFps: 24, gifCaptions: true))
        #expect(TimelineDebugParsing.export("mp4-off") == nil)
    }

    @Test(arguments: [
        ("mp4-off", ExportChoices(format: .mp4, captionExport: .off)),
        ("mp4-burn", ExportChoices(format: .mp4, captionExport: .burnedIn)),
        ("mp4-srt", ExportChoices(format: .mp4, captionExport: .sidecar)),
        ("gif-480-15", ExportChoices(format: .gif, gifWidth: .w480, gifFps: 15)),
        ("gif-720-10-captions", ExportChoices(format: .gif, gifWidth: .w720, gifFps: 10, gifCaptions: true)),
    ])
    func modes(word: String, choices: ExportChoices) {
        #expect(TimelineDebugParsing.mode(word) == choices)
    }

    @Test(arguments: ["mp4", "gif-480", "gif-640-15", "gif-480-30", "gif-480-15-caption", "mov-off", ""])
    func badModes(word: String) {
        #expect(TimelineDebugParsing.mode(word) == nil)
    }
}

@MainActor @Suite struct TimelineDebugStateTests {
    @Test func stateListsWindowsAndLoadFailures() async throws {
        let fixture = try TimelineFixture(plan: [zoom(5, 9)])
        let session = try #require(await fixture.open(try fixture.recording()))
        #expect(await eventually { !session.isPreparing })
        let text = TimelineDebugState.text(fixture.sessions)
        let objects = try #require(try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [[String: Any]])
        #expect(objects.count == 1)
        let first = objects[0]
        #expect(first["file"] as? String == "Recording 1.mp4")
        #expect(first["trim"] as? [Double] == [0, 60])
        #expect(first["zooms"] as? Int == 1)
        #expect(first["automaticZooms"] as? Int == 1)
        #expect(first["captions"] as? Int == 0)
        #expect(first["origin"] as? String == "none")
        #expect(first["notice"] as? String == "No speech found.")
        #expect(first["preparing"] as? Bool == false)
        #expect(first["exporting"] is NSNull)
        #expect(first["saveFailed"] as? Bool == false)
    }
}

@MainActor @Suite struct TimelineSessionsLookupTests {
    @Test func lastAndNamedRecordingsFollowTheBus() async throws {
        let fixture = try TimelineFixture()
        #expect(fixture.sessions.lastRecording == nil)
        let first = try fixture.recording(name: "A.mp4")
        let second = try fixture.recording(name: "B.mp4")
        #expect(fixture.sessions.lastRecording?.id == second.id)
        #expect(fixture.sessions.recording(named: "A.mp4")?.id == first.id)
        fixture.bus.publish(CaptureEvent(change: .deleted, item: second, origin: "quickAccess"))
        #expect(fixture.sessions.lastRecording?.id == first.id)
        #expect(fixture.sessions.recording(named: "B.mp4") == nil)
        var moved = first
        moved.fileURL = fixture.save.appendingPathComponent("C.mp4")
        fixture.bus.publish(CaptureEvent(change: .moved, item: moved, previousURL: first.fileURL, origin: "editor"))
        #expect(fixture.sessions.recording(named: "C.mp4")?.id == first.id)
        let session = try #require(await fixture.open(moved))
        #expect(fixture.sessions.session(named: "C.mp4") === session)
    }
}
