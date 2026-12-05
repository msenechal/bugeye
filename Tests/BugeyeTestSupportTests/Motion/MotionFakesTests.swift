import BugeyeCore
import BugeyeTestSupport
import Foundation
import Synchronization
import Testing

let fakesGeometry = VideoGeometry(
    pixelSize: Size2D(width: 2560, height: 1440), pointSize: Size2D(width: 1280, height: 720), frameRate: 60)

func fakesEdit(duration: Double = 10) -> RecordingEdit {
    RecordingEdit(capture: CaptureID(), duration: duration, geometry: fakesGeometry)
}

let fakesTimeline = TimelineFile(
    header: TimelineHeader(
        take: UUID(), startedAt: Date(timeIntervalSince1970: 0),
        target: TimelineHeader.Target(
            kind: .area, display: DisplayID(1), scale: 2, window: nil,
            area: Rect2D(x: 0, y: 0, width: 1280, height: 720)),
        video: TimelineHeader.Video(width: 2560, height: 1440, fps: 60), cursorHz: 30, hasKeys: true,
        hasElements: true),
    lines: [])

func words(_ texts: [String]) -> SpeechTranscript {
    SpeechTranscript(
        words: texts.enumerated().map { i, text in
            SpokenWord(text: text, range: MediaRange(start: Double(i), end: Double(i) + 0.5))
        })
}

@Suite struct FakeMotionEngineTests {
    @Test func zoomPlanAndActionsReturnWhatWasSet() {
        let engine = FakeMotionEngine()
        let segment = ZoomSegment(range: MediaRange(start: 1, end: 3), scale: 2, focus: .zero, isAutomatic: true)
        let cue = CaptionCue(range: MediaRange(start: 0, end: 1), text: "Click Save", kind: .action)
        engine.plan = [segment]
        engine.actions = [cue]
        #expect(engine.zoomPlan(timeline: fakesTimeline, geometry: fakesGeometry, duration: 10) == [segment])
        #expect(engine.actionCaptions(timeline: fakesTimeline, duration: 10) == [cue])
        #expect(engine.calls == [.zoomPlan(duration: 10), .actionCaptions(duration: 10)])
    }

    @Test func zoomSegmentIsThreeSecondsAtTheCentreAndNilNearTheEnd() throws {
        let engine = FakeMotionEngine()
        let segment = try #require(engine.zoomSegment(at: 2, in: fakesEdit(), timeline: nil))
        #expect(segment.range == MediaRange(start: 2, end: 5))
        #expect(segment.scale == 2 && !segment.isAutomatic)
        #expect(segment.focus == Point2D(x: 640, y: 360))
        #expect(engine.zoomSegment(at: 8, in: fakesEdit(), timeline: nil)?.range == MediaRange(start: 8, end: 10))
        #expect(engine.zoomSegment(at: 9.5, in: fakesEdit(), timeline: nil) == nil)
        #expect(engine.calls == [.zoomSegment(at: 2), .zoomSegment(at: 8), .zoomSegment(at: 9.5)])
    }

    @Test func draftSpansAreFiveWordsAndTimedCuesSpanTheirWords() {
        let engine = FakeMotionEngine()
        let transcript = words(["Open", "the", "settings", "and", "click", "Save", "now"])
        let spans = engine.draftSpans(transcript)
        #expect(
            spans == [
                CaptionSpan(firstWord: 0, lastWord: 4, text: "Open the settings and click"),
                CaptionSpan(firstWord: 5, lastWord: 6, text: "Save now"),
            ])
        let cues = engine.timedCues(spans, transcript: transcript, duration: 10)
        #expect(cues.map(\.range) == [MediaRange(start: 0, end: 4.5), MediaRange(start: 5, end: 6.5)])
        #expect(cues.map(\.text) == ["Open the settings and click", "Save now"])
        #expect(cues.allSatisfy { $0.kind == .speech })
    }

    @Test func captionLinesWrapAt42OnASpace() {
        let engine = FakeMotionEngine()
        let text = "Open the settings window and then click the Save button at the bottom"
        let lines = engine.captionLines(text)
        #expect(lines == ["Open the settings window and then click", "the Save button at the bottom"])
        #expect(lines.allSatisfy { $0.count <= 42 })
        #expect(engine.captionLines("short") == ["short"])
        #expect(engine.calls.first == .captionLines(text))
    }

    @Test func subtitlesNumberTheNonEmptyCues() {
        let engine = FakeMotionEngine()
        var edit = fakesEdit()
        #expect(engine.subtitles(edit) == "")
        edit.captions = [
            CaptionCue(range: MediaRange(start: 0, end: 1), text: "a", kind: .speech),
            CaptionCue(range: MediaRange(start: 1, end: 2), text: "", kind: .manual),
            CaptionCue(range: MediaRange(start: 2, end: 3), text: "b", kind: .speech),
        ]
        #expect(engine.subtitles(edit) == "1\n2\n")
    }

    @Test func composerIsAFakeFrameComposer() {
        let engine = FakeMotionEngine()
        let composer = engine.composer(
            ComposerRequest(
                edit: fakesEdit(), timeline: nil, outputSize: Size2D(width: 480, height: 270), burnCaptions: true,
                measurer: FakeTextMeasurer(), captionScaleHeight: 1440))
        #expect(composer is FakeFrameComposer)
        #expect(composer.outputSize == Size2D(width: 480, height: 270))
        #expect(
            engine.calls == [
                .composer(outputSize: Size2D(width: 480, height: 270), burnCaptions: true, captionScaleHeight: 1440)
            ])
    }
}

@Suite struct FakeFrameComposerTests {
    @Test func drawsTheFrameOverTheOutputAndRecordsTimes() {
        let composer = FakeFrameComposer(outputSize: Size2D(width: 640, height: 360))
        let list = composer.displayList(at: 1.5)
        #expect(
            list
                == DisplayList(
                    size: Size2D(width: 640, height: 360),
                    commands: [.image(imageID: "frame", rect: Rect2D(x: 0, y: 0, width: 640, height: 360))]))
        _ = composer.displayList(at: 0)
        #expect(composer.times == [1.5, 0])
    }
}

@Suite struct FakeCaptionPreparerTests {
    let request = CaptionRequest(
        movie: URL(fileURLWithPath: "/tmp/r.mp4"), capture: CaptureID(), duration: 5, timeline: nil)
    let claude = CaptionResult(
        transcript: nil, cues: [], origin: .onDevice, notice: .claudeFellBack(.unusable), sentToClaude: true)

    @Test func reportsStagesThenReturnsResultsInOrderThenRepeatsTheLast() async {
        let fake = FakeCaptionPreparer(
            results: [claude, .cancelled], stages: [.readingScreen, .cleaning(fraction: 1)])
        let seen = Mutex<[CaptionStage]>([])
        let first = await fake.prepare(request) { stage in seen.withLock { $0.append(stage) } }
        #expect(first == claude && first.sentToClaude)
        #expect(seen.withLock { $0 } == [.readingScreen, .cleaning(fraction: 1)])
        #expect(await fake.prepare(request) { _ in } == .cancelled)
        #expect(await fake.prepare(request) { _ in } == .cancelled)
        #expect(fake.requests.count == 3)
        #expect(fake.requests.first?.capture == request.capture)
    }

    @Test func withoutScriptedResultsSaysNoSpeech() async {
        let result = await FakeCaptionPreparer().prepare(request) { _ in }
        #expect(result == CaptionResult(transcript: nil, cues: [], origin: .none, notice: .noSpeech))
    }

    @Test func aGateHoldsTheResultUntilOpened() async {
        let gate = FakeGate()
        let fake = FakeCaptionPreparer(results: [claude], gate: gate)
        let task = Task { await fake.prepare(request) { _ in } }
        while gate.waiting == 0 { await Task.yield() }
        #expect(fake.requests.count == 1)
        gate.open()
        #expect(await task.value == claude)
    }

    @Test func cancellingWhileHeldReturnsTheCancelledResult() async {
        let gate = FakeGate()
        let fake = FakeCaptionPreparer(results: [claude], gate: gate)
        let task = Task { await fake.prepare(request) { _ in } }
        while gate.waiting == 0 { await Task.yield() }
        task.cancel()
        #expect(await task.value == .cancelled)
    }
}

@Suite struct FakeMediaExporterTests {
    let dir: TempDirectory
    init() throws { dir = try TempDirectory("fake-exporter") }

    func job(_ format: ExportFormat, subtitles: String? = nil) -> ExportJob {
        var edit = fakesEdit(duration: 10)
        edit.trim = MediaRange(start: 1, end: 7)
        return ExportJob(
            source: dir.file("Recording.mp4"), edit: edit, format: format, workFolder: dir.url,
            stem: "Recording (edited)",
            composer: { FakeFrameComposer(outputSize: $0) }, subtitles: subtitles)
    }

    @Test func writesAnMP4AndItsSidecarAndReportsProgress() async throws {
        defer { dir.remove() }
        let fake = FakeMediaExporter()
        let progress = Mutex<[Double]>([])
        let output = try await fake.export(job(.mp4(captions: .sidecar), subtitles: "1\n")) { value in
            progress.withLock { $0.append(value) }
        }
        #expect(output.file.lastPathComponent == "Recording (edited).mp4")
        #expect(output.sidecar?.lastPathComponent == "Recording (edited).srt")
        #expect(FileManager.default.fileExists(atPath: output.file.path))
        #expect(try String(contentsOf: try #require(output.sidecar), encoding: .utf8) == "1\n")
        #expect(output.duration == 6 && output.pixelSize == Size2D(width: 2560, height: 1440) && output.preview == nil)
        #expect(progress.withLock { $0 } == [0, 0.5, 1])
        #expect(fake.jobs.map(\.stem) == ["Recording (edited)"])
    }

    @Test func writesAGifAtThePlannedSize() async throws {
        defer { dir.remove() }
        let output = try await FakeMediaExporter().export(job(.gif(width: .w480, fps: 15, burnCaptions: false))) { _ in
        }
        #expect(output.file.lastPathComponent == "Recording (edited).gif")
        #expect(output.sidecar == nil)
        #expect(output.pixelSize == Size2D(width: 480, height: 270))
    }

    @Test func throwsItsScriptedError() async {
        defer { dir.remove() }
        let fake = FakeMediaExporter(failure: .notEnoughSpace)
        await #expect(throws: ExportError.notEnoughSpace) { try await fake.export(job(.mp4(captions: .off))) { _ in } }
        #expect(fake.jobs.count == 1)
        #expect(!FileManager.default.fileExists(atPath: dir.file("Recording (edited).mp4").path))
    }

    @Test func aGateHoldsItAndCancellingThrowsCancelledAndLeavesNoFile() async throws {
        defer { dir.remove() }
        let gate = FakeGate()
        let fake = FakeMediaExporter(gate: gate)
        let job = job(.mp4(captions: .off))
        let task = Task { try await fake.export(job) { _ in } }
        while gate.waiting == 0 { await Task.yield() }
        task.cancel()
        await #expect(throws: ExportError.cancelled) { try await task.value }
        #expect(try FileManager.default.contentsOfDirectory(atPath: dir.url.path).isEmpty)
    }

    @Test func anOpenedGateLetsItFinish() async throws {
        defer { dir.remove() }
        let gate = FakeGate()
        let fake = FakeMediaExporter(gate: gate)
        let job = job(.mp4(captions: .off))
        let task = Task { try await fake.export(job) { _ in } }
        while gate.waiting == 0 { await Task.yield() }
        gate.open()
        #expect(try await task.value.file.lastPathComponent == "Recording (edited).mp4")
    }
}
