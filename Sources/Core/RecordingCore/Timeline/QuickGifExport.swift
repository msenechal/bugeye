import BugeyeCore
import BugeyeFeatures
import Foundation

/// Quick Access ⋯ → `Export GIF…` (§5.9, contracts B8, N33, L20): the whole recording as a GIF, without a window,
/// with the document's zooms and captions (the open window's, else the stored one), or the automatic plan and no
/// captions; the remembered GIF choices; delivered as a new capture. Nothing is written to `Edits/`.
@MainActor
public final class QuickGifExport {
    let ports: TimelinePorts
    weak var presenter: (any TimelineAppPresenter)?
    /// The open window's current document, if any.
    var openDocument: (@MainActor (CaptureID) -> RecordingEdit?)?
    var onStatus: (@MainActor (String) -> Void)?

    private struct Running {
        var task: Task<Void, Never>?
        var panel: (any GifExportPanel)?
        let generation: Int
    }

    private var running: [CaptureID: Running] = [:]
    private var generation = 0

    init(ports: TimelinePorts) {
        self.ports = ports
    }

    public var isRunning: Bool { !running.isEmpty }

    public func isRunning(_ id: CaptureID) -> Bool { running[id] != nil }

    /// The handler's state: disabled while an export of that capture runs.
    public func state(for item: CaptureItem) -> QuickAccessActionState {
        running[item.id] == nil ? .enabled : .disabled
    }

    /// Starts the export; the task ends when it is delivered, cancelled or failed.
    @discardableResult
    public func perform(_ item: CaptureItem) -> Task<Void, Never> {
        guard running[item.id] == nil else { return Task {} }
        generation += 1
        let generation = generation
        running[item.id] = Running(task: nil, panel: nil, generation: generation)
        onStatus?("running")
        ports.log("quick gif started \(item.fileURL.lastPathComponent)")
        let task = Task { [weak self] in
            guard let self else { return }
            await self.run(item, generation: generation)
        }
        running[item.id]?.task = task
        return task
    }

    private func run(_ item: CaptureItem, generation: Int) async {
        let ports = ports
        let loaded = await RecordingLoader.load(
            item, movieInfo: ports.movieInfo, store: ports.store, motion: ports.motion, home: ports.home,
            timeout: ports.openTimeout)
        guard isCurrent(item.id, generation) else { return }
        let recording: LoadedRecording
        switch loaded {
        case .failure(let failure):
            ports.log("quick gif \(item.fileURL.lastPathComponent) failed: \(failure.reason)")
            finish(item.id, status: "error: \(TimelineStrings.openFailedMessage)")
            presenter?.showAppAlert(title: TimelineStrings.openFailedTitle, message: TimelineStrings.openFailedMessage)
            return
        case .success(let value):
            recording = value
        }

        var edit = openDocument?(item.id) ?? recording.document(for: item.id)
        edit.trim = MediaRange(start: 0, end: edit.duration)
        edit = edit.normalized()
        let settings = TimelineSettings.load(from: ports.settings)
        let format = settings.gifFormat(hasCaptions: edit.hasCaptionsInTrim)
        let source = ports.bus.item(item.id) ?? item
        let summary = ExportSheetModel(
            choices: ExportChoices(settings), captionsDisabled: false, sourceSize: edit.geometry.pixelSize,
            duration: edit.outputDuration
        ).summary(for: ExportChoices(format: .gif, gifWidth: settings.gifWidth, gifFps: settings.gifFps))
        let panel = presenter?.showGifPanel(
            title: TimelineStrings.gifPanelTitle(fileName: source.fileURL.lastPathComponent), summary: summary,
            cancel: { [weak self] in self?.cancel(item.id) })
        running[item.id]?.panel = panel

        let job = TimelineExportJob(
            source: source, edit: edit, format: format, timeline: recording.timeline, ports: ports)
        let progress: @Sendable (Double) -> Void = { [weak self] fraction in
            Task { @MainActor in
                guard let self, self.isCurrent(item.id, generation) else { return }
                self.running[item.id]?.panel?.setProgress(fraction)
            }
        }
        let outcome = await job.run(progress: progress)
        guard isCurrent(item.id, generation) else { return }
        switch outcome {
        case .delivered(let delivered):
            finish(item.id, status: delivered.fileURL.lastPathComponent)
        case .cancelled:
            finish(item.id, status: "error: cancelled")
        case .failed(let description):
            finish(item.id, status: "error: \(description)")
            presenter?.showAppAlert(title: TimelineStrings.exportFailedTitle, message: description)
        }
    }

    /// Cancel, closing the panel, or `deleted` of the source: no file, nothing on the clipboard.
    public func cancel(_ id: CaptureID) {
        guard let entry = running[id] else { return }
        entry.task?.cancel()
        finish(id, status: "error: cancelled")
    }

    public func cancelAll() {
        for id in Array(running.keys) { cancel(id) }
    }

    private func isCurrent(_ id: CaptureID, _ generation: Int) -> Bool {
        running[id]?.generation == generation && !Task.isCancelled
    }

    private func finish(_ id: CaptureID, status: String) {
        guard let entry = running.removeValue(forKey: id) else { return }
        entry.panel?.close()
        onStatus?(status)
    }
}
