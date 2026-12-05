import BugeyeCore
import BugeyeFeatures
import Foundation

/// The open timeline windows and every rule about them as a set (§5.1, §5.7, §5.9, L13, L16): one window per capture,
/// the bus events, Quick Access `Export GIF…`, quitting and the debug state.
@MainActor
public final class TimelineSessions {
    public let ports: TimelinePorts
    public let quickGif: QuickGifExport
    public weak var presenter: (any TimelineAppPresenter)? {
        didSet { quickGif.presenter = presenter }
    }
    /// Builds the window for a loaded session; the manager keeps it until the session closes.
    public var makeWindow: (@MainActor (TimelineSession) -> any TimelineWindow)?

    private var sessions: [CaptureID: TimelineSession] = [:]
    private var windows: [CaptureID: any TimelineWindow] = [:]
    private var order: [CaptureID] = []
    private var opening: [CaptureID: Task<Void, Never>] = [:]
    private var subscription: CaptureSubscription?
    /// Recordings in the order they were created, for the debug commands' `last` and file names.
    private var recordings: [CaptureID] = []
    /// Closed windows' last writes, awaited when quitting.
    private var closeSaves: [Task<Void, Never>] = []
    /// `timeline.lastExport`: `running`, the delivered file name, or `error: <description>`.
    public private(set) var lastExport: String?
    /// Load failures by file name, for `timeline.state` (L27).
    public private(set) var loadFailures: [String: String] = [:]

    public init(ports: TimelinePorts) {
        self.ports = ports
        quickGif = QuickGifExport(ports: ports)
        quickGif.openDocument = { [weak self] id in self?.sessions[id]?.document }
        quickGif.onStatus = { [weak self] status in self?.lastExport = status }
        subscription = ports.bus.subscribe { [weak self] event in self?.handle(event) }
    }

    public func session(_ id: CaptureID) -> TimelineSession? { sessions[id] }
    /// In opening order.
    public var openSessions: [TimelineSession] { order.compactMap { sessions[$0] } }

    /// Opens a window on the recording, or brings its window forward (§5.1 step 1). The returned task ends once the
    /// window is shown or the load failed.
    @discardableResult
    public func open(_ item: CaptureItem) -> Task<Void, Never> {
        if let session = sessions[item.id] {
            session.window?.bringForward()
            return Task {}
        }
        if let task = opening[item.id] { return task }
        let ports = ports
        let task = Task { [weak self] in
            let result = await RecordingLoader.load(
                item, movieInfo: ports.movieInfo, store: ports.store, motion: ports.motion, home: ports.home,
                timeout: ports.openTimeout)
            self?.finishOpening(item, result)
        }
        opening[item.id] = task
        return task
    }

    private func finishOpening(_ item: CaptureItem, _ result: Result<LoadedRecording, RecordingLoadFailure>) {
        // A load `finish()` dropped while quitting opens nothing (final review of #53, 12).
        guard opening.removeValue(forKey: item.id) != nil else { return }
        let current = ports.bus.item(item.id) ?? item
        let name = current.fileURL.lastPathComponent
        guard !ports.store.isDeleted(item.id) else { return }
        switch result {
        case .failure(let failure):
            loadFailures[name] = failure.reason
            ports.log("open \(name) failed: \(failure.reason)")
            presenter?.showAppAlert(title: TimelineStrings.openFailedTitle, message: TimelineStrings.openFailedMessage)
        case .success(let loaded):
            loadFailures[name] = nil
            let session = TimelineSession(item: current, loaded: loaded, ports: ports)
            session.onClosed = { [weak self] session in self?.closed(session) }
            session.onExportStatus = { [weak self] status in self?.lastExport = status }
            sessions[item.id] = session
            order.append(item.id)
            if let window = makeWindow?(session) {
                windows[item.id] = window
                session.window = window
            }
            session.start()
        }
    }

    private func closed(_ session: TimelineSession) {
        if let save = session.closeSave { closeSaves.append(save) }
        sessions[session.id] = nil
        windows[session.id] = nil
        order.removeAll { $0 == session.id }
    }

    // MARK: Bus (L13, L16)

    private func handle(_ event: CaptureEvent) {
        switch event.change {
        case .created where event.item.kind == .recording:
            recordings.removeAll { $0 == event.item.id }
            recordings.append(event.item.id)
        case .moved, .saved:
            sessions[event.item.id]?.fileChanged(event.item)
        case .deleted where event.item.kind == .recording:
            let id = event.item.id
            recordings.removeAll { $0 == id }
            ports.store.markDeleted(id)
            opening[id]?.cancel()
            quickGif.cancel(id)
            sessions[id]?.closeForDeletion()
        default:
            break
        }
    }

    // MARK: Lookup (debug commands)

    /// The newest recording still known to the bus.
    public var lastRecording: CaptureItem? {
        recordings.reversed().lazy.compactMap { self.ports.bus.item($0) }.first
    }

    /// The newest known recording with this file name.
    public func recording(named name: String) -> CaptureItem? {
        recordings.reversed().lazy.compactMap { self.ports.bus.item($0) }.first { $0.fileURL.lastPathComponent == name }
    }

    /// The open window on a file of this name.
    public func session(named name: String) -> TimelineSession? {
        openSessions.first { $0.fileName == name }
    }

    // MARK: Quitting (§5.5, §5.9)

    /// Every running export, window or Quick Access.
    public var isExporting: Bool { sessions.values.contains { $0.isExporting } || quickGif.isRunning }

    /// The termination gate's ask: one alert for every running export; Keep Exporting cancels the quit.
    public func shouldQuit() async -> Bool {
        guard isExporting else { return true }
        // No presenter to ask (never in the app): stop (final review of #44, M6).
        if let presenter, await !presenter.confirmStopExportForQuit() { return false }
        for session in sessions.values { session.cancelExport() }
        quickGif.cancelAll()
        return true
    }

    /// The termination gate's finish: every window closes as on a user close (`editingEnded`, `closed()`, its last
    /// write, L15; final review of #44, I3), then every write is awaited.
    public func finish() async {
        for task in opening.values { task.cancel() }
        opening = [:]
        for session in openSessions {
            if let window = session.window { window.close() }
            session.windowDidClose()
        }
        let saves = closeSaves
        closeSaves = []
        for save in saves { await save.value }
        _ = await ports.store.waitForIdle()
    }

    /// Removes stale `Export-*` work folders, off the main actor (L26).
    public func removeStaleExportFolders(now: Date = Date()) async {
        let home = ports.home
        await Task.detached { EditStore.removeStaleExportFolders(home: home, now: now) }.value
    }
}
