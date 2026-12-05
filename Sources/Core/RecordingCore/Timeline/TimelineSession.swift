import BugeyeCore
import BugeyeFeatures
import Foundation

/// One timeline window's document and every rule about it (L14): editing with undo, the preview composer, captions
/// preparation, autosave, export and delivery. The window draws from it and forwards input to it.
@MainActor
public final class TimelineSession {
    public let id: CaptureID
    /// The capture as last known (`moved` and `saved` update it, L13).
    public private(set) var item: CaptureItem
    public private(set) var document: RecordingEdit
    public let timeline: TimelineFile?
    /// The automatic plan at opening was empty (for the status line).
    public let planIsEmpty: Bool
    public private(set) var selection: TimelineSelection?
    public private(set) var playhead: Double
    public private(set) var isPlaying = false
    /// The current preparation stage, while one runs.
    public private(set) var stage: CaptionStage?
    public private(set) var isPreparing = false
    /// The caption line after a result, for this window session only (L25).
    public private(set) var captionsNotice: String?
    /// From the first failed save until one succeeds (L21).
    public private(set) var saveFailed = false
    /// The running export's progress, nil when none runs (L12).
    public private(set) var exportProgress: Double?
    public private(set) var isClosed = false

    public weak var window: (any TimelineWindow)?

    let ports: TimelinePorts
    /// Told once when the window closed (the manager forgets the session).
    var onClosed: (@MainActor (TimelineSession) -> Void)?
    /// Told when an export starts, ends or fails: `running`, the delivered file name, `error: <description>`.
    var onExportStatus: (@MainActor (String) -> Void)?

    private var undoStack = UndoStack<RecordingEdit>()
    private var dragBase: RecordingEdit?
    /// The last Add Caption, for L19.
    private var pendingAdd: (id: UUID, token: Int, editedBefore: Bool)?
    private var transcript: SpeechTranscript?
    private var preparation: Task<Void, Never>?
    private var preparationGeneration = 0
    private var exportTask: Task<Void, Never>?
    private var exportGeneration = 0
    private var deleted = false

    // Preview composer (§5.4, L22).
    private var viewPixels = Size2D(width: 0, height: 0)
    private var composerGeneration = 0
    private var lastComposerStart: ContinuousClock.Instant?
    private var trailingComposer: Task<Void, Never>?

    // Autosave (L3, L21).
    private var savedDocument: RecordingEdit?
    private var saveTimer: Task<Void, Never>?
    private var saving = false
    private var saveAgain = false
    /// The write in flight, so the close's write lands after it.
    private var runningSave: Task<Void, Never>?

    init(item: CaptureItem, loaded: LoadedRecording, ports: TimelinePorts) {
        id = item.id
        self.item = item
        self.ports = ports
        timeline = loaded.timeline
        planIsEmpty = loaded.plan.isEmpty
        document = loaded.document(for: item.id)
        savedDocument = loaded.stored
        transcript = loaded.transcript
        playhead = document.trim.start
    }

    // MARK: Derived state

    public var fileName: String { item.fileURL.lastPathComponent }
    public var hasTimeline: Bool { timeline != nil }
    public var canUndo: Bool { undoStack.canUndo }
    public var canRedo: Bool { undoStack.canRedo }
    /// ⋯ → Re-plan Zoom is disabled without a timeline.
    public var canReplanZoom: Bool { hasTimeline }
    /// ⋯ → Redo Captions is disabled while preparing.
    public var canRedoCaptions: Bool { !isPreparing }
    public var isExporting: Bool { exportProgress != nil }

    /// The status line (§5.2): the save failure, else the captions line, else the zoom note, else empty.
    public var statusLine: String {
        if saveFailed { return TimelineStrings.saveFailed }
        if isPreparing, let stage { return TimelineStrings.stage(stage) }
        if let captionsNotice { return captionsNotice }
        if !hasTimeline { return TimelineStrings.noTimeline }
        if planIsEmpty { return TimelineStrings.noClicks }
        return ""
    }

    /// The caption part of the status line, for `timeline.state`'s `notice`.
    public var captionsLine: String? {
        if isPreparing, let stage { return TimelineStrings.stage(stage) }
        return captionsNotice
    }

    public var transportTime: String {
        TimelineStrings.transportTime(playhead: playhead, duration: document.duration)
    }

    public var selectedZoom: ZoomSegment? {
        guard case .zoom(let id) = selection else { return nil }
        return document.zoom.first { $0.id == id }
    }

    public var selectedCaption: CaptionCue? {
        guard case .caption(let id) = selection else { return nil }
        return document.captions.first { $0.id == id }
    }

    /// L10: a zoom selected while paused shows the frame unzoomed with the yellow frame.
    public var showsZoomFrame: Bool { selectedZoom != nil && !isPlaying }

    // MARK: Opening and closing

    /// Shows the window (§5.1 step 5) and starts preparation if the captions were never made (step 6).
    func start() {
        ports.documentWindows.opened()
        ports.bus.publish(CaptureEvent(change: .editingStarted, item: item, origin: TimelineModule.origin))
        window?.show()
        rebuildComposer(force: true)
        ports.log(
            "open \(fileName) timeline=\(hasTimeline) zooms=\(document.zoom.count)")
        if document.captionOrigin == .none && !document.captionsEdited {
            startPreparation(redo: false)
        }
    }

    /// Asks before closing during an export (§5.5); true when the window may close.
    public func shouldClose() async -> Bool {
        guard isExporting else { return true }
        guard await window?.confirmStopExport() == true else { return false }
        cancelExport()
        return true
    }

    /// The window closed, however it closed: cancels the work, saves unless deleted, `editingEnded` then `closed()`,
    /// exactly once (L15).
    public func windowDidClose() {
        guard !isClosed else { return }
        // An empty caption still selected goes as on deselect (L19; final review of #44, I2).
        if selectedCaption?.text.isEmpty == true { select(nil) }
        let wasExporting = isExporting
        isClosed = true
        preparation?.cancel()
        preparationGeneration += 1
        exportTask?.cancel()
        exportGeneration += 1
        exportProgress = nil
        trailingComposer?.cancel()
        composerGeneration += 1
        saveTimer?.cancel()
        if wasExporting { onExportStatus?("error: cancelled") }
        if !deleted { closeSave = finalSave() }
        let current = ports.bus.item(id) ?? item
        ports.bus.publish(CaptureEvent(change: .editingEnded, item: current, origin: TimelineModule.origin))
        ports.documentWindows.closed()
        ports.log("closed \(fileName)")
        onClosed?(self)
    }

    /// `deleted` (L13, L16): the store already dropped later writes; the close doesn't save.
    func closeForDeletion() {
        deleted = true
        saveTimer?.cancel()
        if let window {
            window.close()
        }
        windowDidClose()
    }

    /// `moved` and `saved` (L13).
    func fileChanged(_ item: CaptureItem) {
        self.item = item
        window?.stateChanged()
    }

    // MARK: Editing (§5.4)

    /// One committed operation: one undo step when it changed the document.
    @discardableResult
    private func perform(_ operation: (RecordingEdit) -> RecordingEdit) -> Int? {
        let before = document
        let after = operation(before)
        guard after != before else { return nil }
        let token = undoStack.record(before)
        document = after
        documentChanged()
        return token
    }

    private func documentChanged(save: Bool = true) {
        if let selection, !TimelineEditor.contains(document, selection) { self.selection = nil }
        if save { scheduleSave() }
        rebuildComposer()
        window?.stateChanged()
    }

    /// Replaces the document as one undo step (`timeline.set`).
    public func replaceDocument(_ edit: RecordingEdit) {
        var edit = edit
        edit.capture = id
        perform { _ in edit.normalized() }
    }

    public func undo() {
        guard let previous = undoStack.undo(current: document) else { return }
        pendingAdd = nil
        document = previous
        documentChanged()
    }

    public func redo() {
        guard let next = undoStack.redo(current: document) else { return }
        pendingAdd = nil
        document = next
        documentChanged()
    }

    public func setTrimStartAtPlayhead() { perform { TimelineEditor.setTrimStart($0, to: playhead) } }
    public func setTrimEndAtPlayhead() { perform { TimelineEditor.setTrimEnd($0, to: playhead) } }
    public func resetTrim() { perform(TimelineEditor.resetTrim) }

    public func setZoomScale(_ scale: Double) {
        guard let zoom = selectedZoom else { return }
        perform { TimelineEditor.setZoomScale($0, id: zoom.id, scale: scale) }
    }

    public func setZoomFollowsPointer(_ follows: Bool) {
        guard let zoom = selectedZoom else { return }
        perform { TimelineEditor.setZoomFollowsPointer($0, id: zoom.id, follows) }
    }

    /// Return, or the field ending editing (§5.4).
    public func commitCaptionText(_ text: String) {
        guard let cue = selectedCaption else { return }
        perform { TimelineEditor.setCaptionText($0, id: cue.id, text) }
    }

    /// The field's text for the caption it was typed for, whatever is selected now (claude-review on #47).
    public func commitCaptionText(_ text: String, for id: UUID) {
        perform { TimelineEditor.setCaptionText($0, id: id, text) }
    }

    public func addZoomAtPlayhead() { addZoom(at: playhead) }

    /// Selects the new segment; nil from the engine → a beep, nothing else.
    public func addZoom(at t: Double) {
        guard let added = TimelineEditor.addZoom(document, at: t, motion: ports.motion, timeline: timeline) else {
            window?.beep()
            return
        }
        perform { _ in added.edit }
        select(.zoom(added.id))
    }

    public func addCaptionAtPlayhead() { addCaption(at: playhead) }

    /// Inside a cue or with less than 0.3 s free → a beep. The new cue is selected; the window focuses its field.
    public func addCaption(at t: Double) {
        let editedBefore = document.captionsEdited
        guard let added = TimelineEditor.addCaption(document, at: t) else {
            window?.beep()
            return
        }
        select(nil)
        let token = perform { _ in added.edit }
        pendingAdd = token.map { (added.id, $0, editedBefore) }
        selection = .caption(added.id)
        window?.stateChanged()
    }

    public func deleteSelection() {
        guard let selection else { return }
        perform { TimelineEditor.delete($0, selection) }
    }

    public func replanZoom() {
        guard let timeline else { return }
        let plan = ports.motion.zoomPlan(timeline: timeline, geometry: document.geometry, duration: document.duration)
        perform { TimelineEditor.replanZoom($0, plan: plan) }
    }

    public func removeAllZooms() { perform(TimelineEditor.removeAllZooms) }
    public func removeAllCaptions() { perform(TimelineEditor.removeAllCaptions) }

    /// Selecting something else (or nothing) first deletes an empty caption being left: with its Add, no undo step,
    /// and `captionsEdited` as before the Add (L19, plan P6).
    public func select(_ next: TimelineSelection?) {
        guard next != selection else { return }
        if let cue = selectedCaption, cue.text.isEmpty {
            if let pending = pendingAdd, pending.id == cue.id, undoStack.dropLast(ifToken: pending.token) {
                var edit = TimelineEditor.delete(document, .caption(cue.id))
                edit.captionsEdited = pending.editedBefore
                document = edit
                pendingAdd = nil
                selection = next
                documentChanged()
                return
            }
            pendingAdd = nil
            selection = next
            perform { TimelineEditor.delete($0, .caption(cue.id)) }
            return
        }
        selection = next
        rebuildComposer()
        window?.stateChanged()
    }

    // MARK: Drags: live, one undo step at mouse-up (L4)

    public func beginDrag() {
        dragBase = document
    }

    public func dragTrim(_ edge: BlockEdge, to t: Double) {
        drag { edit in
            edge == .start ? TimelineEditor.setTrimStart(edit, to: t) : TimelineEditor.setTrimEnd(edit, to: t)
        }
    }

    public func dragZoom(_ id: UUID, moveTo start: Double) {
        drag { TimelineEditor.moveZoom($0, id: id, toStart: start) }
    }

    public func dragZoom(_ id: UUID, edge: BlockEdge, to t: Double) {
        drag { TimelineEditor.resizeZoom($0, id: id, edge: edge, to: t) }
    }

    public func dragCaption(_ id: UUID, moveTo start: Double) {
        drag { TimelineEditor.moveCaption($0, id: id, toStart: start) }
    }

    public func dragCaption(_ id: UUID, edge: BlockEdge, to t: Double) {
        drag { TimelineEditor.resizeCaption($0, id: id, edge: edge, to: t) }
    }

    /// The yellow frame (L10): the selected zoom's focus, in recorded points.
    public func dragFocus(to point: Point2D) {
        guard let zoom = selectedZoom else { return }
        drag { TimelineEditor.setZoomFocus($0, id: zoom.id, point) }
    }

    public func endDrag() {
        guard let base = dragBase else { return }
        dragBase = nil
        guard document != base else { return }
        undoStack.record(base)
        pendingAdd = nil
        documentChanged()
    }

    private func drag(_ operation: (RecordingEdit) -> RecordingEdit) {
        guard let base = dragBase else { return }
        document = operation(base)
        documentChanged(save: false)
    }

    // MARK: Playhead and playback (§5.4)

    /// A click or drag on the ruler or filmstrip: moves the playhead and pauses.
    public func movePlayhead(to t: Double) {
        playhead = t.isFinite ? min(max(t, 0), document.duration) : playhead
        setPlaying(false)
    }

    public func stepFrames(_ count: Int) {
        movePlayhead(to: playhead + Double(count) / document.geometry.frameRate)
    }

    public func stepSeconds(_ count: Int) {
        movePlayhead(to: playhead + Double(count))
    }

    /// Plays from the playhead, or from the trim start when the playhead is outside the trim.
    public func togglePlay() {
        if isPlaying {
            setPlaying(false)
            return
        }
        if playhead < document.trim.start || playhead >= document.trim.end - 1e-9 { playhead = document.trim.start }
        setPlaying(true)
    }

    /// The player's time while playing; stops at the trim end.
    public func playbackAdvanced(to t: Double) {
        guard isPlaying, t.isFinite else { return }
        if t >= document.trim.end {
            playhead = document.trim.end
            setPlaying(false)
        } else {
            playhead = max(t, 0)
            window?.stateChanged()
        }
    }

    private func setPlaying(_ playing: Bool) {
        let wasShowingFrame = showsZoomFrame
        isPlaying = playing
        if showsZoomFrame != wasShowingFrame { rebuildComposer() }
        window?.stateChanged()
    }

    // MARK: Preview composer (§5.4, L10, L22, L31)

    /// The preview view's pixel size changed (resize, backing scale): rebuilt, at most 10 times a second.
    public func previewPixelsChanged(_ pixels: Size2D) {
        guard pixels != viewPixels else { return }
        viewPixels = pixels
        rebuildComposer()
    }

    /// Starts a build now, or once the interval since the last one has passed; only the newest build is applied.
    private func rebuildComposer(force: Bool = false) {
        guard !isClosed else { return }
        let now = ContinuousClock.now
        if !force, let last = lastComposerStart, now - last < ports.composerInterval {
            guard trailingComposer == nil else { return }
            let wait = ports.composerInterval - (now - last)
            trailingComposer = Task { [weak self] in
                try? await Task.sleep(for: wait)
                guard !Task.isCancelled, let self else { return }
                self.trailingComposer = nil
                self.buildComposer()
            }
            return
        }
        trailingComposer?.cancel()
        trailingComposer = nil
        buildComposer()
    }

    private func buildComposer() {
        guard !isClosed else { return }
        lastComposerStart = ContinuousClock.now
        composerGeneration += 1
        let generation = composerGeneration
        var edit = document
        if showsZoomFrame { edit.zoom = [] }
        let request = ComposerRequest(
            edit: edit, timeline: timeline,
            outputSize: ports.previewSize(viewPixels, document.geometry.pixelSize), burnCaptions: true,
            measurer: ports.measurer, captionScaleHeight: document.geometry.pixelSize.height)
        let motion = ports.motion
        Task { [weak self] in
            let composer = await Task.detached { motion.composer(request) }.value
            guard let self, !self.isClosed, generation == self.composerGeneration else { return }
            self.window?.updatePreview(composer)
        }
    }

    // MARK: Captions (§5.3, L8, L25, L32)

    public func redoCaptions() {
        guard !isPreparing else { return }
        startPreparation(redo: true)
    }

    private func startPreparation(redo: Bool) {
        preparation?.cancel()
        preparationGeneration += 1
        let generation = preparationGeneration
        isPreparing = true
        stage = nil
        captionsNotice = nil
        window?.stateChanged()
        let request = CaptionRequest(
            movie: item.fileURL, capture: id, duration: document.duration, timeline: timeline,
            transcript: transcript)
        let captions = ports.captions
        let onStage: @Sendable (CaptionStage) -> Void = { [weak self] stage in
            Task { @MainActor in self?.stageArrived(stage, generation: generation) }
        }
        preparation = Task { [weak self] in
            let result = await captions.prepare(request, progress: onStage)
            guard let self, !Task.isCancelled else { return }
            self.receive(result, generation: generation, redo: redo)
        }
    }

    private func stageArrived(_ stage: CaptionStage, generation: Int) {
        guard generation == preparationGeneration, isPreparing, !isClosed else { return }
        self.stage = stage
        window?.stateChanged()
    }

    private func receive(_ result: CaptionResult, generation: Int, redo: Bool) {
        guard generation == preparationGeneration, !isClosed else { return }
        isPreparing = false
        stage = nil
        if let fresh = result.transcript {
            transcript = fresh
            let store = ports.store
            let id = id
            Task.detached { await store.saveTranscript(fresh, for: id) }
        }
        if redo {
            perform { edit in
                var edit = edit
                edit.captions = result.cues
                edit.captionOrigin = result.origin
                edit.captionsEdited = false
                return edit.normalized()
            }
            captionsNotice = result.message
            ports.log("captions \(result.origin.rawValue) \(result.cues.count) cues")
        } else if !document.captionsEdited {
            func apply(_ edit: RecordingEdit) -> RecordingEdit {
                var edit = edit
                edit.captions = result.cues
                edit.captionOrigin = result.origin
                return edit.normalized()
            }
            document = apply(document)
            dragBase = dragBase.map(apply)
            undoStack.rewrite(apply)
            captionsNotice = result.message
            ports.log("captions \(result.origin.rawValue) \(result.cues.count) cues")
            documentChanged()
        } else {
            captionsNotice = TimelineStrings.captionsDiscarded
            ports.log("captions discarded (edited)")
        }
        window?.stateChanged()
    }

    // MARK: Autosave (L3, L21)

    private func scheduleSave() {
        guard !deleted, !isClosed else { return }
        saveTimer?.cancel()
        let delay = ports.autosaveDelay
        saveTimer = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    /// Writes the document if it changed since the last write, or a write failed; one write at a time.
    func saveNow() {
        guard !deleted else { return }
        guard document != savedDocument || saveFailed else { return }
        guard !saving else {
            saveAgain = true
            return
        }
        saving = true
        let snapshot = document
        let store = ports.store
        let write = Task { await store.save(snapshot) }
        runningSave = Task { _ = await write.value }
        Task { [weak self] in
            let outcome = await write.value
            guard let self else { return }
            self.saving = false
            switch outcome {
            case .written:
                self.savedDocument = snapshot
                if self.saveFailed {
                    self.saveFailed = false
                    self.window?.stateChanged()
                }
            case .dropped:
                self.savedDocument = snapshot
            case .failed(let code):
                self.ports.log("save failed: \(code)")
                if !self.saveFailed {
                    self.saveFailed = true
                    self.window?.stateChanged()
                }
            }
            if self.saveAgain {
                self.saveAgain = false
                if self.document != self.savedDocument { self.saveNow() }
            }
        }
    }

    /// True once no write is running or pending (for quitting and tests).
    var isSaving: Bool { saving }

    /// The close's write, chained after any write still running, and not tied to the session's life (final review
    /// of #44, I1): the manager awaits it when quitting.
    private(set) var closeSave: Task<Void, Never>?

    private func finalSave() -> Task<Void, Never>? {
        guard document != savedDocument || saveFailed else { return runningSave }
        let snapshot = document
        let store = ports.store
        let log = ports.log
        let previous = runningSave
        return Task {
            await previous?.value
            if case .failed(let code) = await store.save(snapshot) { log("save failed: \(code)") }
        }
    }

    // MARK: Export (§5.5, §5.6, L11, L12, L24)

    /// The sheet's model, from the remembered choices and the document's trim.
    public func exportSheet() -> ExportSheetModel {
        ExportSheetModel(
            choices: ExportChoices(TimelineSettings.load(from: ports.settings)),
            captionsDisabled: !document.hasCaptionsInTrim, sourceSize: document.geometry.pixelSize,
            duration: document.trim.duration)
    }

    /// Export with the sheet's choices; the choices are remembered (L11) except caption choices shown disabled (L24).
    /// One export at a time per window (L12).
    public func export(_ choices: ExportChoices) {
        guard !isExporting, !isClosed else { return }
        let sheet = exportSheet()
        sheet.savedSettings(after: choices, previous: TimelineSettings.load(from: ports.settings)).save(
            to: ports.settings)
        let snapshot = document
        let format = choices.exportFormat(hasCaptions: snapshot.hasCaptionsInTrim)
        exportGeneration += 1
        let generation = exportGeneration
        exportProgress = 0
        onExportStatus?("running")
        window?.stateChanged()
        ports.log("export \(format.logName) started")
        let job = TimelineExportJob(
            source: item, edit: snapshot, format: format, timeline: timeline, ports: ports)
        let onProgress: @Sendable (Double) -> Void = { [weak self] fraction in
            Task { @MainActor in self?.progressArrived(fraction, generation: generation) }
        }
        exportTask = Task { [weak self] in
            let result = await job.run(progress: onProgress)
            guard let self, generation == self.exportGeneration else { return }
            self.exportProgress = nil
            self.exportTask = nil
            switch result {
            case .delivered(let item):
                self.onExportStatus?(item.fileURL.lastPathComponent)
            case .cancelled:
                self.onExportStatus?("error: cancelled")
            case .failed(let description):
                self.onExportStatus?("error: \(description)")
                self.window?.showAlert(title: TimelineStrings.exportFailedTitle, message: description)
            }
            self.window?.stateChanged()
        }
    }

    private func progressArrived(_ fraction: Double, generation: Int) {
        guard generation == exportGeneration, let current = exportProgress, fraction >= current else { return }
        exportProgress = fraction
        window?.stateChanged()
    }

    /// Cancel in the sheet: the task is cancelled, the sheet closes, nothing is delivered.
    public func cancelExport() {
        guard isExporting else { return }
        exportGeneration += 1
        exportTask?.cancel()
        exportTask = nil
        exportProgress = nil
        onExportStatus?("error: cancelled")
        window?.stateChanged()
    }
}

/// One export, window or Quick Access: a work folder, the exporter, delivery, then the folder removed (§5.5, §5.9).
struct TimelineExportJob: Sendable {
    enum Outcome: Sendable {
        case delivered(CaptureItem)
        case cancelled
        /// The alert's message: an `ExportError` description or the writer's.
        case failed(String)
    }

    let source: CaptureItem
    let edit: RecordingEdit
    let format: ExportFormat
    let timeline: TimelineFile?
    let motion: any MotionEngine
    let exporter: any MediaExporting
    let measurer: any TextMeasuring
    let delivery: TimelineDelivery
    let home: String
    let log: @Sendable (String) -> Void

    init(
        source: CaptureItem, edit: RecordingEdit, format: ExportFormat, timeline: TimelineFile?,
        ports: TimelinePorts
    ) {
        self.source = source
        self.edit = edit
        self.format = format
        self.timeline = timeline
        motion = ports.motion
        exporter = ports.exporter
        measurer = ports.measurer
        delivery = ports.delivery
        home = ports.home
        log = ports.log
    }

    func run(progress: @escaping @Sendable (Double) -> Void) async -> Outcome {
        let folder = CaptureFolders.temp(home: home)
            .appendingPathComponent(EditStore.exportFolderPrefix + UUID().uuidString, isDirectory: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            log("export failed: notEnoughSpace")
            return .failed(ExportError.notEnoughSpace.errorDescription ?? "")
        }
        let edit = edit
        let timeline = timeline
        let motion = motion
        let measurer = measurer
        let burn: Bool
        let subtitles: String?
        switch format {
        case .mp4(let captions):
            burn = captions == .burnedIn
            subtitles = captions == .sidecar ? motion.subtitles(edit) : nil
        case .gif(_, _, let burnCaptions):
            burn = burnCaptions
            subtitles = nil
        }
        let job = ExportJob(
            source: source.fileURL, edit: edit, format: format, workFolder: folder,
            stem: ExportNaming.stem(for: source.fileURL, format: format),
            composer: { size in
                motion.composer(
                    ComposerRequest(
                        edit: edit, timeline: timeline, outputSize: size, burnCaptions: burn, measurer: measurer))
            }, subtitles: subtitles)
        let output: ExportOutput
        do throws(ExportError) {
            output = try await exporter.export(job, progress: progress)
        } catch .cancelled {
            return .cancelled
        } catch {
            log("export failed: \(error.caseName)")
            return .failed(error.errorDescription ?? "")
        }
        if Task.isCancelled { return .cancelled }
        do throws(TimelineDelivery.Failure) {
            let item = try await delivery.deliver(
                output, format: format, source: source, sourcePixelWidth: edit.geometry.pixelSize.width)
            log("delivered \(item.fileURL.lastPathComponent)")
            return .delivered(item)
        } catch {
            if error.isCancelled { return .cancelled }
            log("export failed: delivery")
            return .failed(error.description)
        }
    }
}
