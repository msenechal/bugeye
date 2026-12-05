import BugeyeCore
import BugeyeTestSupport
import Foundation
import Testing

@Suite struct FakeCaptionCleanerTests {
    let chunk = CleanupChunk(
        firstWord: 4, words: ["so", "open", "settings"],
        draft: [CaptionSpan(firstWord: 4, lastWord: 6, text: "so open settings")], vocabulary: ["Settings"])

    @Test func answersInOrderThenUppercasesTheDraft() async throws {
        let scripted = [CaptionSpan(firstWord: 5, lastWord: 6, text: "Open Settings.")]
        let fake = FakeCaptionCleaner(answers: [.success(scripted), .failure(.busy)])
        #expect(await fake.availability() == .ready)
        #expect(try await fake.clean(chunk) == scripted)
        await #expect(throws: CleanupFailure.busy) { try await fake.clean(chunk) }
        #expect(try await fake.clean(chunk) == [CaptionSpan(firstWord: 4, lastWord: 6, text: "SO OPEN SETTINGS")])
        #expect(fake.chunks == [chunk, chunk, chunk])
        #expect(fake.availabilityCalls == 1)
    }

    @Test func reportsItsScriptedAvailability() async {
        let fake = FakeCaptionCleaner(availability: .unavailable(.appleIntelligenceOff))
        #expect(await fake.availability() == .unavailable(.appleIntelligenceOff))
    }

    @Test func aCancelledHoldThrowsCancelled() async {
        let gate = FakeGate()
        let fake = FakeCaptionCleaner(gate: gate)
        let chunk = chunk
        let task = Task { () async -> CleanupFailure? in
            do {
                _ = try await fake.clean(chunk)
                return nil
            } catch { return error as? CleanupFailure }
        }
        while gate.waiting == 0 { await Task.yield() }
        task.cancel()
        #expect(await task.value == .cancelled)
    }
}

@Suite struct FakeScreenTextTests {
    @Test func returnsItsLinesAndRecordsTimes() async {
        let fake = FakeScreenText(lines: ["GitHub", "Neo4j Browser"])
        #expect(
            await fake.lines(movie: URL(fileURLWithPath: "/m.mov"), times: [0.5, 2]) == ["GitHub", "Neo4j Browser"])
        #expect(fake.calls == [[0.5, 2]])
    }

    @Test func aCancelledHoldReturnsNothing() async {
        let gate = FakeGate()
        let fake = FakeScreenText(lines: ["GitHub"], gate: gate)
        let task = Task { await fake.lines(movie: URL(fileURLWithPath: "/m.mov"), times: [0.5]) }
        while gate.waiting == 0 { await Task.yield() }
        task.cancel()
        #expect(await task.value == [])
    }
}
