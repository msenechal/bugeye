import AICore
import BugeyeCore
import BugeyeTestSupport
import Foundation
import Synchronization
import Testing

/// `count` words "w0 w1 …", 0.5 s each.
func words(_ count: Int) -> SpeechTranscript {
    SpeechTranscript(
        words: (0..<count).map {
            SpokenWord(text: "w\($0)", range: MediaRange(start: Double($0) * 0.5, end: Double($0) * 0.5 + 0.4))
        })
}

func spokenTranscript(_ text: String) -> SpeechTranscript {
    SpeechTranscript(
        words: text.components(separatedBy: " ").enumerated().map {
            SpokenWord(text: $0.element, range: MediaRange(start: Double($0.offset), end: Double($0.offset) + 0.5))
        })
}

/// A Claude answer that keeps the request's draft, each text uppercased (valid for the validator).
func claudeEcho(_ request: LLMRequest) -> String {
    guard case .text(let body)? = request.messages.first?.content.first,
        let object = try? JSONSerialization.jsonObject(with: Data(body.utf8)) as? [String: Any],
        let draft = object["draft"] as? [[String: Any]]
    else { return "{}" }
    let captions = draft.map { item -> [String: Any] in
        ["first": item["first"]!, "last": item["last"]!, "text": (item["text"] as! String).uppercased()]
    }
    let data = try! JSONSerialization.data(withJSONObject: ["captions": captions])
    return String(decoding: data, as: UTF8.self)
}

/// An `LLMClient` that answers each request with a script entry, or with `claudeEcho` once the script is used up.
final class ScriptedClaude: LLMClient {
    enum Step { case echo, fail(LLMError), reply(LLMResponse) }
    private let state: Mutex<(steps: [Step], requests: [LLMRequest])>

    init(_ steps: [Step] = []) { state = Mutex((steps, [])) }

    var requests: [LLMRequest] { state.withLock { $0.requests } }

    func send(_ request: LLMRequest) async throws(LLMError) -> LLMResponse {
        let step = state.withLock { state -> Step in
            state.requests.append(request)
            return state.steps.isEmpty ? .echo : state.steps.removeFirst()
        }
        switch step {
        case .echo: return FakeLLM.reply(claudeEcho(request))
        case .fail(let error): throw error
        case .reply(let response): return response
        }
    }
}

final class LogLines: Sendable {
    private let lines = Mutex<[String]>([])
    var all: [String] { lines.withLock { $0 } }
    func append(_ line: String) { lines.withLock { $0.append(line) } }
}

final class Sleeps: Sendable {
    private let sleeps = Mutex<[Duration]>([])
    var all: [Duration] { sleeps.withLock { $0 } }
    func append(_ duration: Duration) { sleeps.withLock { $0.append(duration) } }
}

final class Stages: Sendable {
    private let stages = Mutex<[CaptionStage]>([])
    var all: [CaptionStage] { stages.withLock { $0 } }
    func append(_ stage: CaptionStage) { stages.withLock { $0.append(stage) } }
}

struct Harness {
    var speech = FakeSpeechTranscriber(result: .success(words(12)))
    var onDevice = FakeCaptionCleaner()
    var llm = ScriptedClaude()
    var screen = FakeScreenText(lines: ["Keynote GitHub"])
    var motion = FakeMotionEngine()
    var store = InMemorySettingsStore()
    var log = LogLines()
    var stages = Stages()
    var slept = Sleeps()
    var timeline: TimelineFile? = testTimeline([])
    var cached: SpeechTranscript?
    var screenBudget: Duration = .seconds(15)

    mutating func useClaude() {
        store.setValue(.string("claude"), forKey: CaptionSettings.Key.cleanup)
        store.setValue(.bool(true), forKey: CaptionSettings.Key.claudeAgreed)
    }

    var pipeline: CaptionPipeline {
        let slept = slept
        let log = log
        return CaptionPipeline(
            speech: speech, onDevice: onDevice, claude: ClaudeCaptionCleaner(client: llm, model: { "claude-opus-5-5" }),
            screen: screen, motion: motion, settings: store, log: { log.append($0) }, screenBudget: screenBudget,
            sleep: { duration in
                // The screen budget really waits (tests hold the reader); the busy retry returns at once.
                if duration >= .seconds(15) { try await Task.sleep(for: duration) } else { slept.append(duration) }
            })
    }

    var request: CaptionRequest {
        CaptionRequest(
            movie: URL(fileURLWithPath: "/tmp/r.mov"), capture: CaptureID(), duration: 60, timeline: timeline,
            transcript: cached)
    }

    func run() async -> CaptionResult {
        let stages = stages
        return await pipeline.prepare(request) { stages.append($0) }
    }
}

@Suite struct CaptionPipelineOutcomeTests {
    @Test func allClaude() async {
        var h = Harness()
        h.useClaude()
        let result = await h.run()
        #expect(result.origin == .claude)
        #expect(result.notice == .cleanedByClaude)
        #expect(result.sentToClaude)
        #expect(result.cues.map(\.text) == ["W0 W1 W2 W3 W4", "W5 W6 W7 W8 W9", "W10 W11"])
        #expect(h.llm.requests.count == 1)
        #expect(h.onDevice.chunks.isEmpty)
        #expect(result.message == "Captions cleaned up by Claude. Sent: transcript text and matching on-screen words.")
    }

    @Test func allOnDevice() async {
        let h = Harness()
        let result = await h.run()
        #expect(result.origin == .onDevice)
        #expect(result.notice == .cleanedOnDevice)
        #expect(!result.sentToClaude)
        #expect(h.llm.requests.isEmpty)
        #expect(result.cues.map(\.text) == ["W0 W1 W2 W3 W4", "W5 W6 W7 W8 W9", "W10 W11"])
        #expect(result.transcript == words(12))
    }

    @Test func claudeWithoutConsentIsOnDevice() async {
        let h = Harness()
        h.store.setValue(.string("claude"), forKey: CaptionSettings.Key.cleanup)
        let result = await h.run()
        #expect(result.origin == .onDevice && h.llm.requests.isEmpty)
    }

    @Test func aRefusalOfTheFirstChunkFallsBackOnDeviceAndSaysSent() async {
        var h = Harness()
        h.useClaude()
        let refusal = LLMResponse(
            id: "r", model: "m", stopReason: .refusal(category: nil), text: "", inputTokens: 1, outputTokens: 1)
        h.llm = ScriptedClaude([.reply(refusal)])
        let result = await h.run()
        #expect(result.origin == .onDevice)
        #expect(result.notice == .claudeFellBack(.declined))
        #expect(result.sentToClaude)
        #expect(
            result.message
                == "Claude couldn't clean up the captions (Claude declined), so this Mac did. Sent to Claude: transcript text and matching on-screen words."
        )
        #expect(h.onDevice.chunks.count == 1)
    }

    @Test func aClaudeFailureAfterOneChunkIsMixed() async {
        var h = Harness()
        h.useClaude()
        h.speech = FakeSpeechTranscriber(result: .success(words(625)))  // 125 spans: Claude chunks of 120 and 5
        h.llm = ScriptedClaude([.echo, .fail(.transport("offline"))])
        let result = await h.run()
        #expect(result.origin == .mixed)
        #expect(result.notice == .claudeFellBack(.unreachable))
        #expect(result.sentToClaude)
        #expect(h.llm.requests.count == 2)
        #expect(h.onDevice.chunks.count == 1)
        #expect(result.cues.count == 125)
    }

    @Test func noKeySendsNothing() async {
        var h = Harness()
        h.useClaude()
        h.llm = ScriptedClaude([.fail(.missingKey)])
        let result = await h.run()
        #expect(result.notice == .claudeFellBack(.noKey))
        #expect(result.origin == .onDevice)
        #expect(!result.sentToClaude)
        #expect(result.message == "Claude couldn't clean up the captions (no API key is saved), so this Mac did.")
    }

    @Test func someRawIsPartlyRawWithTheFirstRawReason() async {
        var h = Harness()
        h.speech = FakeSpeechTranscriber(result: .success(words(60)))  // 12 spans: on-device chunks of 8 and 4
        h.onDevice = FakeCaptionCleaner(answers: [.failure(.failed)])
        let result = await h.run()
        #expect(result.origin == .mixed)
        #expect(result.notice == .partlyRaw(claude: nil, onDevice: .failed))
        #expect(result.cues.first?.text == "w0 w1 w2 w3 w4")  // raw = the draft
        #expect(result.cues.last?.text == "W55 W56 W57 W58 W59")
    }

    @Test func unavailableOnDeviceIsAllRaw() async {
        var h = Harness()
        h.onDevice = FakeCaptionCleaner(availability: .unavailable(.appleIntelligenceOff))
        let result = await h.run()
        #expect(result.origin == .raw)
        #expect(result.notice == .raw(claude: nil, onDevice: .appleIntelligenceOff))
        #expect(result.message == "Captions are the raw transcript (Apple Intelligence is off).")
        #expect(h.onDevice.chunks.isEmpty)
    }

    @Test func claudeFailedAndOnDeviceUnavailableIsRawWithBothReasons() async {
        var h = Harness()
        h.useClaude()
        h.llm = ScriptedClaude([.fail(.http(status: 401, type: "authentication_error", message: nil))])
        h.onDevice = FakeCaptionCleaner(availability: .unavailable(.notReady))
        let result = await h.run()
        #expect(result.origin == .raw)
        #expect(result.notice == .raw(claude: .keyRejected, onDevice: .notReady))
        #expect(result.sentToClaude)
    }

    @Test func claudeThenRawIsPartlyRawWithTheClaudeReason() async {
        var h = Harness()
        h.useClaude()
        h.speech = FakeSpeechTranscriber(result: .success(words(625)))
        h.llm = ScriptedClaude([.echo, .fail(.http(status: 403, type: "permission_error", message: nil))])
        h.onDevice = FakeCaptionCleaner(availability: .unavailable(.notSupported))
        let result = await h.run()
        #expect(result.origin == .mixed)
        #expect(result.notice == .partlyRaw(claude: .refused, onDevice: .notSupported))
        #expect(result.sentToClaude)
    }

    @Test func aSchemaRejectionIsUnusable() async {
        var h = Harness()
        h.useClaude()
        h.llm = ScriptedClaude([
            .fail(.http(status: 400, type: "invalid_request_error", message: "output_config.format: invalid schema"))
        ])
        let result = await h.run()
        #expect(result.notice == .claudeFellBack(.unusable))
    }

    @Test func aRejectedAnswerFallsBack() async {
        var h = Harness()
        h.useClaude()
        h.llm = ScriptedClaude([.reply(FakeLLM.reply(#"{"captions":[{"first":0,"last":11,"text":"Buy now!"}]}"#))])
        let result = await h.run()
        #expect(result.notice == .claudeFellBack(.unusable))
        #expect(result.origin == .onDevice)
    }

    @Test func aRejectedOnDeviceAnswerIsRawFailed() async {
        var h = Harness()
        h.onDevice = FakeCaptionCleaner(answers: [.success([CaptionSpan(firstWord: 0, lastWord: 11, text: "Nope")])])
        let result = await h.run()
        #expect(result.notice == .raw(claude: nil, onDevice: .failed))
    }
}

@Suite struct CaptionPipelineOnDeviceTests {
    @Test func busyIsRetriedOnceAfterTwoSecondsThenRaw() async {
        var h = Harness()
        h.onDevice = FakeCaptionCleaner(answers: [.failure(.busy), .failure(.busy)])
        let result = await h.run()
        #expect(result.notice == .raw(claude: nil, onDevice: .busy))
        #expect(h.slept.all == [.seconds(2)])
        #expect(h.onDevice.chunks.count == 2)
        #expect(h.log.all.filter { $0.hasSuffix("onDevice busy") }.count == 2)
    }

    @Test func busyThenCleanIsCleaned() async {
        var h = Harness()
        h.onDevice = FakeCaptionCleaner(answers: [.failure(.busy)])
        let result = await h.run()
        #expect(result.notice == .cleanedOnDevice)
    }

    @Test func tooLongSplitsTheChunkInHalves() async {
        var h = Harness()
        h.speech = FakeSpeechTranscriber(result: .success(words(20)))  // 4 spans
        h.onDevice = FakeCaptionCleaner(answers: [.failure(.tooLong), .success([]), .failure(.failed)])
        // The first half's empty answer is rejected (failed); the second half's failure is raw too.
        var result = await h.run()
        #expect(h.onDevice.chunks.map(\.draft.count) == [4, 2, 2])
        #expect(result.notice == .raw(claude: nil, onDevice: .failed))
        h.onDevice = FakeCaptionCleaner(answers: [.failure(.tooLong)])
        result = await h.run()
        #expect(result.notice == .cleanedOnDevice)
        #expect(h.onDevice.chunks.map(\.draft.count) == [4, 2, 2])
    }

    @Test func onDeviceChunksGetTheLocalVocabularyAndClaudeTheSpokenOne() async {
        var h = Harness()
        h.speech = FakeSpeechTranscriber(result: .success(spokenTranscript("open keynote and the settings")))
        h.screen = FakeScreenText(lines: ["Keynote Finder", "Salaries2026.xlsx"])
        _ = await h.run()
        #expect(h.onDevice.chunks.first?.vocabulary.first == "Keynote")
        #expect(h.onDevice.chunks.first?.vocabulary.contains("Finder") == true)
        h.useClaude()
        _ = await h.run()
        guard case .text(let body)? = h.llm.requests.first?.messages.first?.content.first else {
            Issue.record("no request")
            return
        }
        #expect(body.contains(#""on_screen":["Keynote"]"#))
    }
}

@Suite struct CaptionPipelineTranscriptTests {
    @Test func theTranscriberGetsTheLocalVocabularyAfterTheScreenIsRead() async {
        let h = Harness()
        _ = await h.run()
        #expect(h.speech.calls.first?.vocabulary == ["GitHub", "Keynote"])
        #expect(h.screen.calls.count == 1)
        #expect(h.screen.calls.first?.count == 12)
        #expect(h.stages.all.first == .readingScreen)
        #expect(h.stages.all.contains(.cleaning(fraction: 1)))
    }

    @Test func unsupportedSkipsScreenAndTranscription() async {
        var h = Harness()
        h.speech = FakeSpeechTranscriber(availability: .unsupported)
        let result = await h.run()
        #expect(h.speech.calls.isEmpty && h.screen.calls.isEmpty)
        #expect(result == CaptionResult(transcript: nil, cues: [], origin: .none, notice: .transcriptionUnavailable))
    }

    @Test func transcriptionFailuresGiveTheirNotices() async {
        let cases: [(SpeechFailure, CaptionNotice)] = [
            (.downloadFailed, .modelDownloadFailed), (.unsupported, .transcriptionUnavailable),
            (.failed("timeout"), .transcriptionFailed),
        ]
        for (failure, notice) in cases {
            var h = Harness()
            h.speech = FakeSpeechTranscriber(availability: .needsDownload, result: .failure(failure))
            let result = await h.run()
            #expect(result == CaptionResult(transcript: nil, cues: [], origin: .none, notice: notice))
            #expect(!h.log.all.contains(where: { $0.contains("timeout") }))
        }
    }

    @Test func aFailureWithActionsKeepsTheFailureNotice() async {
        var h = Harness()
        h.speech = FakeSpeechTranscriber(result: .failure(.downloadFailed))
        let click = CaptionCue(range: MediaRange(start: 1, end: 2), text: "Click Play", kind: .action)
        h.motion = FakeMotionEngine(actions: [click])
        let result = await h.run()
        #expect(result == CaptionResult(transcript: nil, cues: [click], origin: .actions, notice: .modelDownloadFailed))
    }

    @Test func noWordsGiveActionCaptionsWithTimelineAndSetting() async {
        var h = Harness()
        h.speech = FakeSpeechTranscriber(result: .success(SpeechTranscript(words: [])))
        let click = CaptionCue(range: MediaRange(start: 1, end: 2), text: "Click Play", kind: .action)
        h.motion = FakeMotionEngine(actions: [click])
        var result = await h.run()
        #expect(result.origin == .actions && result.notice == .actions && result.cues == [click])
        #expect(result.message == "No speech found. Captions describe your clicks and shortcuts.")
        #expect(result.transcript == SpeechTranscript(words: []))

        h.store.setValue(.bool(false), forKey: CaptionSettings.Key.describeActions)
        result = await h.run()
        #expect(result.origin == .none && result.notice == .noSpeech && result.cues.isEmpty)

        h.store.setValue(nil, forKey: CaptionSettings.Key.describeActions)
        h.timeline = nil
        result = await h.run()
        #expect(result.origin == .none && result.notice == .noSpeech)

        h.timeline = testTimeline([])
        h.motion = FakeMotionEngine(actions: [])
        result = await h.run()
        #expect(result.notice == .noSpeech)
    }

    @Test func aCachedTranscriptSkipsTranscriptionAndScreenReading() async {
        var h = Harness()
        h.cached = words(7)
        let result = await h.run()
        #expect(h.speech.calls.isEmpty && h.screen.calls.isEmpty)
        #expect(result.transcript == words(7))
        #expect(result.notice == .cleanedOnDevice)
    }

    @Test func screenReadingStopsAtItsBudget() async {
        var h = Harness()
        let gate = FakeGate()
        h.screen = FakeScreenText(lines: ["GitHub"], gate: gate)
        h.screenBudget = .milliseconds(10)
        // The harness's sleep returns at once below 15 s, so the reader is cancelled as soon as it starts.
        let result = await h.run()
        #expect(result.notice == .cleanedOnDevice)
        #expect(h.speech.calls.first?.vocabulary == [])
    }
}

@Suite struct CaptionPipelineCancellationTests {
    func cancelled(_ h: Harness, gate: FakeGate) async -> CaptionResult {
        let pipeline = h.pipeline
        let request = h.request
        let task = Task { await pipeline.prepare(request) { _ in } }
        while gate.waiting == 0 { await Task.yield() }
        task.cancel()
        return await task.value
    }

    @Test func cancelledBeforeStarting() async {
        let h = Harness()
        let pipeline = h.pipeline
        let request = h.request
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await pipeline.prepare(request) { _ in }
        }
        #expect(await task.value == .cancelled)
        #expect(h.speech.calls.isEmpty)
    }

    @Test func whileReadingTheScreen() async {
        var h = Harness()
        let gate = FakeGate()
        h.screen = FakeScreenText(gate: gate)
        #expect(await cancelled(h, gate: gate) == .cancelled)
        #expect(h.speech.calls.isEmpty)
    }

    @Test func whileTranscribing() async {
        var h = Harness()
        let gate = FakeGate()
        h.speech = FakeSpeechTranscriber(result: .success(words(12)), gate: gate)
        #expect(await cancelled(h, gate: gate) == .cancelled)
    }

    @Test func whileCleaningOnDevice() async {
        var h = Harness()
        let gate = FakeGate()
        h.onDevice = FakeCaptionCleaner(gate: gate)
        #expect(await cancelled(h, gate: gate) == .cancelled)
    }

    @Test func whileCleaningWithClaude() async {
        var h = Harness()
        h.useClaude()
        let gate = FakeGate()
        h.llm = ScriptedClaude()
        let held = HeldClaude(gate: gate)
        let pipeline = CaptionPipeline(
            speech: h.speech, onDevice: h.onDevice, claude: ClaudeCaptionCleaner(client: held, model: { "m" }),
            screen: h.screen, motion: h.motion, settings: h.store, log: { _ in })
        let request = h.request
        let task = Task { await pipeline.prepare(request) { _ in } }
        while gate.waiting == 0 { await Task.yield() }
        task.cancel()
        #expect(await task.value == .cancelled)
    }
}

/// Holds every request on a gate; a cancelled wait is a transport error, as `URLSession` reports it.
final class HeldClaude: LLMClient {
    let gate: FakeGate
    init(gate: FakeGate) { self.gate = gate }
    func send(_ request: LLMRequest) async throws(LLMError) -> LLMResponse {
        do { try await gate.wait() } catch { throw .transport("cancelled") }
        return FakeLLM.reply("{}")
    }
}

@Suite struct CaptionPipelineReasonTests {
    @Test func claudeFailuresMapToReasons() {
        let cases: [(CleanupFailure, ClaudeFallbackReason)] = [
            (.missingKey, .noKey), (.llm(.missingKey), .noKey), (.llm(.refused(category: "cyber")), .declined),
            (.llm(.truncated), .unusable), (.llm(.decoding("x")), .unusable), (.unusable, .unusable),
            (.llm(.http(status: 400, type: "invalid_request_error", message: "bad schema")), .unusable),
            (.llm(.http(status: 400, type: "invalid_request_error", message: "model not found")), .refused),
            (.llm(.http(status: 401, type: nil, message: nil)), .keyRejected),
            (.llm(.http(status: 404, type: nil, message: nil)), .refused),
            (.llm(.http(status: 529, type: nil, message: nil)), .unreachable),
            (.llm(.http(status: 429, type: nil, message: nil)), .unreachable),
            (.llm(.transport("offline")), .unreachable),
        ]
        for (failure, reason) in cases { #expect(CaptionPipeline.claudeReason(for: failure) == reason, "\(failure)") }
    }
}

@Suite struct CaptionPipelinePrivacyTests {
    @Test func logLinesCarryCaseNamesOnly() async {
        var h = Harness()
        h.useClaude()
        h.speech = FakeSpeechTranscriber(result: .success(spokenTranscript("open keynote and click save")))
        h.llm = ScriptedClaude([.fail(.decoding("…secret answer text…"))])
        h.screen = FakeScreenText(lines: ["Keynote private note"])
        let result = await h.run()
        #expect(result.notice == .claudeFellBack(.unusable))
        let log = h.log.all
        #expect(log.contains("chunk 1/1 claude decoding"))
        #expect(log.contains("chunk 1/1 onDevice ok"))
        #expect(log.contains(where: { $0.hasPrefix("prepare ") && $0.hasSuffix(" cleanup=claude") }))
        #expect(log.contains(where: { $0.hasPrefix("screen 1 lines ") }))
        #expect(log.contains(where: { $0.hasPrefix("transcribed 5 words in ") }))
        #expect(log.contains("vocabulary local=1 claude=1"))
        #expect(log.contains("result origin=onDevice cues=1 sent=true"))
        for line in log {
            for secret in ["secret", "keynote", "Keynote", "save", "private", "note"] {
                #expect(!line.contains(secret), "\(line)")
            }
        }
    }

    @Test func nothingTypedOrSecretReachesClaude() async throws {
        var h = Harness()
        h.useClaude()
        let key = "sk-ant-api03-AbCdEfGhIjKlMnOpQrStUvWx0123"
        h.speech = FakeSpeechTranscriber(
            result: .success(spokenTranscript("my key is \(key) and I open GitHub to save it")))
        h.screen = FakeScreenText(lines: [
            "Dear Sam the merger closes on Friday keep it quiet", "Hunter2Password!Zq9", "GitHub",
        ])
        let llm = FakeLLM()
        let pipeline = CaptionPipeline(
            speech: h.speech, onDevice: h.onDevice, claude: ClaudeCaptionCleaner(client: llm, model: { "m" }),
            screen: h.screen, motion: h.motion, settings: h.store, log: { _ in })
        _ = await pipeline.prepare(h.request) { _ in }
        let request = try #require(llm.requests.first)
        let bytes = String(describing: request)
        #expect(!bytes.contains("sk-ant"))
        #expect(!bytes.contains("merger") && !bytes.contains("Dear Sam"))
        #expect(!bytes.contains("Hunter2Password"))
        #expect(bytes.contains("[redacted]"))
        #expect(bytes.contains("GitHub"))
    }
}

@Suite struct CaptionPipelineReviewTests {
    /// Final review of #41, I1: the reason shown is the first raw chunk's.
    @Test func theFirstRawChunksReasonIsShown() async {
        var h = Harness()
        h.speech = FakeSpeechTranscriber(result: .success(words(60)))  // on-device chunks of 8 and 4 spans
        h.onDevice = FakeCaptionCleaner(answers: [.failure(.busy), .failure(.busy), .failure(.failed)])
        let result = await h.run()
        #expect(result.notice == .raw(claude: nil, onDevice: .busy))
    }

    /// Final review of #41, I2: after a Claude failure the rest is re-chunked for the on-device model.
    @Test func aClaudeFailureReChunksForTheOnDeviceModel() async {
        var h = Harness()
        h.useClaude()
        h.speech = FakeSpeechTranscriber(result: .success(words(625)))  // 125 spans
        h.llm = ScriptedClaude([.fail(.transport("offline"))])
        let result = await h.run()
        #expect(h.onDevice.chunks.map(\.draft.count) == Array(repeating: 8, count: 15) + [5])
        #expect(h.log.all.contains("chunk 1/16 onDevice ok"))
        #expect(result.notice == .claudeFellBack(.unreachable))
    }

    /// Final review of #41, M5: a client's own missing-key failure sends nothing either.
    @Test func anLLMMissingKeyFailureIsNotSent() async {
        var h = Harness()
        h.useClaude()
        let pipeline = CaptionPipeline(
            speech: h.speech, onDevice: h.onDevice,
            claude: FakeCaptionCleaner(answers: [.failure(.llm(.missingKey))]), screen: h.screen, motion: h.motion,
            settings: h.store, log: { _ in })
        let result = await pipeline.prepare(h.request) { _ in }
        #expect(result.notice == .claudeFellBack(.noKey))
        #expect(!result.sentToClaude)
    }
}
