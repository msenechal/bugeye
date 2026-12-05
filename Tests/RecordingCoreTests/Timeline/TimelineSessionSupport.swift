import BugeyeCore
import BugeyeFeatures
import BugeyeTestSupport
import Foundation
import RecordingCore
import Synchronization
import Testing

/// Scripted movie facts (plan P11), optionally held on a gate.
final class FakeMovieInfo: MovieInfo {
    private let result: Mutex<Result<MovieFacts, MovieLoadError>>
    private let gate: FakeGate?

    init(
        _ facts: MovieFacts = MovieFacts(
            duration: 60, naturalSize: Size2D(width: 2880, height: 1800), frameRate: 30),
        gate: FakeGate? = nil
    ) {
        result = Mutex(.success(facts))
        self.gate = gate
    }

    func fail(_ error: MovieLoadError) { result.withLock { $0 = .failure(error) } }

    func load(_ movie: URL) async throws(MovieLoadError) -> MovieFacts {
        if let gate { try? await gate.wait() }
        return try result.withLock { $0 }.get()
    }
}

/// Records what the session asks of its window.
@MainActor final class FakeTimelineWindow: TimelineWindow {
    weak var session: TimelineSession?
    var shown = 0
    var broughtForward = 0
    var closes = 0
    var stateChanges = 0
    var composers: [any FrameComposing] = []
    var alerts: [(title: String, message: String)] = []
    var beeps = 0
    var stopAnswer = true
    var stopAsked = 0

    func show() { shown += 1 }
    func bringForward() { broughtForward += 1 }
    func close() {
        closes += 1
        session?.windowDidClose()
    }
    func stateChanged() { stateChanges += 1 }
    func updatePreview(_ composer: any FrameComposing) { composers.append(composer) }
    func showAlert(title: String, message: String) { alerts.append((title, message)) }
    func beep() { beeps += 1 }
    func confirmStopExport() async -> Bool {
        stopAsked += 1
        return stopAnswer
    }
}

@MainActor final class FakeGifPanel: GifExportPanel {
    var progress: [Double] = []
    var closed = 0
    let cancel: @MainActor () -> Void
    init(cancel: @escaping @MainActor () -> Void) { self.cancel = cancel }
    func setProgress(_ fraction: Double) { progress.append(fraction) }
    func close() { closed += 1 }
}

@MainActor final class FakeTimelinePresenter: TimelineAppPresenter {
    var alerts: [(title: String, message: String)] = []
    var quitAnswer = true
    var quitAsked = 0
    var panels: [(title: String, summary: String, panel: FakeGifPanel)] = []

    func showAppAlert(title: String, message: String) { alerts.append((title, message)) }
    func confirmStopExportForQuit() async -> Bool {
        quitAsked += 1
        return quitAnswer
    }
    func showGifPanel(title: String, summary: String, cancel: @escaping @MainActor () -> Void) -> any GifExportPanel {
        let panel = FakeGifPanel(cancel: cancel)
        panels.append((title, summary, panel))
        return panel
    }
}

/// Polls `condition` every millisecond for up to `limit`; never spins the run loop.
@MainActor func eventually(_ limit: Duration = .seconds(3), _ condition: @MainActor () -> Bool) async -> Bool {
    let deadline = ContinuousClock.now + limit
    while !condition() {
        guard ContinuousClock.now < deadline else { return false }
        try? await Task.sleep(for: .milliseconds(1))
    }
    return true
}

/// Every piece the timeline needs, with fakes.
@MainActor final class TimelineFixture {
    let home: TempDirectory
    let save: URL
    let bus = CaptureEventBus()
    var policies: [ActivationPolicy] = []
    var underflows = 0
    private(set) var documentWindows: DocumentWindows!
    let settings = InMemorySettingsStore()
    let metadata = FakeFileMetadataStore()
    let clipboard = FakeClipboard()
    let notifier = FakeNotifier()
    let decorations: ThumbnailDecorations
    let recorder: CaptureEventRecorder
    let motion: FakeMotionEngine
    let captions: FakeCaptionPreparer
    let exporter: FakeMediaExporter
    let movieInfo: FakeMovieInfo
    let store: EditStore
    let log = LogLines()
    let presenter = FakeTimelinePresenter()
    var windows: [CaptureID: FakeTimelineWindow] = [:]
    private(set) var sessions: TimelineSessions!
    var previewSizes: [Size2D] = []

    init(
        plan: [ZoomSegment] = [], captions: FakeCaptionPreparer = FakeCaptionPreparer(),
        exporter: FakeMediaExporter = FakeMediaExporter(), movieInfo: FakeMovieInfo = FakeMovieInfo(),
        autosaveDelay: Duration = .milliseconds(20), composerInterval: Duration = .milliseconds(100)
    ) throws {
        home = try TempDirectory("timeline-session")
        save = home.url.appendingPathComponent("Pictures/Bugeye", isDirectory: true)
        try FileManager.default.createDirectory(at: save, withIntermediateDirectories: true)
        decorations = ThumbnailDecorations(bus: bus)
        recorder = CaptureEventRecorder(bus)
        motion = FakeMotionEngine(plan: plan)
        self.captions = captions
        self.exporter = exporter
        self.movieInfo = movieInfo
        let log = log
        store = EditStore(home: home.url.path, log: { log.append($0) })
        documentWindows = DocumentWindows(
            apply: { [unowned self] in self.policies.append($0) },
            onUnderflow: { [unowned self] in self.underflows += 1 })
        let save = save
        let delivery = TimelineDelivery(
            ports: TimelineDelivery.Ports(
                fileWriter: CaptureFileWriter(metadata: metadata), bus: bus, decorations: decorations,
                clipboard: clipboard, notifier: notifier, settings: settings, home: home.url.path,
                saveFolder: { save }))
        let ports = TimelinePorts(
            motion: motion, captions: captions, exporter: exporter, movieInfo: movieInfo,
            measurer: FakeTextMeasurer(), previewSize: { view, _ in Size2D(width: view.width, height: view.height) },
            store: store, bus: bus, documentWindows: documentWindows, delivery: delivery, settings: settings,
            home: home.url.path, log: { log.append($0) }, autosaveDelay: autosaveDelay,
            composerInterval: composerInterval, openTimeout: .seconds(2))
        sessions = TimelineSessions(ports: ports)
        sessions.presenter = presenter
        sessions.makeWindow = { [unowned self] session in
            let window = FakeTimelineWindow()
            window.session = session
            self.windows[session.id] = window
            return window
        }
    }

    /// A recording in the save folder, published as `created`, with a timeline unless asked not to.
    func recording(name: String = "Recording 1.mp4", timeline: Bool = true) throws -> CaptureItem {
        let id = CaptureID()
        let movie = save.appendingPathComponent(name)
        try Data("movie".utf8).write(to: movie)
        try metadata.setValue(Data(id.description.utf8), CaptureFileWriter.identityAttribute, at: movie)
        try metadata.setValue(Data("app".utf8), "dev.msenechal.bugeye.provenance", at: movie)
        if timeline {
            let header = TimelineHeader(
                take: UUID(), startedAt: Date(timeIntervalSince1970: 1_800_000_000),
                target: TimelineHeader.Target(
                    kind: .area, display: DisplayID(1), scale: 2, window: nil,
                    area: Rect2D(x: 0, y: 0, width: 1440, height: 900)),
                video: TimelineHeader.Video(width: 2880, height: 1800, fps: 30), cursorHz: 60, hasKeys: false,
                hasElements: false)
            let url = EventTimeline.url(for: id, home: home.url.path)
            try FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data((TimelineLineEncoder.header(header) + "\n").utf8).write(to: url)
        }
        let item = CaptureItem(
            id: id, fileURL: movie, isSaved: true, kind: .recording, createdAt: Date(), pixelsPerPoint: 2,
            duration: 60)
        bus.publish(CaptureEvent(change: .created, item: item, origin: "recording"))
        return item
    }

    /// Opens and waits for the window (or the failure).
    @discardableResult
    func open(_ item: CaptureItem) async -> TimelineSession? {
        await sessions.open(item).value
        return sessions.session(item.id)
    }

    func window(_ session: TimelineSession) -> FakeTimelineWindow { windows[session.id]! }
}
