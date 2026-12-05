import AVFoundation
import AppKit
import BugeyeCore
import RecordingCore
import SwiftUI

/// The window's content: forwards §5.2's keys to the session unless the caption field is editing.
@MainActor
final class TimelineContentView: NSView, NSMenuItemValidation {
    weak var controller: TimelineWindowController?

    override var acceptsFirstResponder: Bool { true }

    override func keyDown(with event: NSEvent) {
        if controller?.handleKey(event) != true { super.keyDown(with: event) }
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
            event.charactersIgnoringModifiers == "e"
        {
            controller?.showExportSheet()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    // The main menu's actions, answered by the first responder so NSWindow's own undo manager never takes them
    // (final review of #47, I4).
    @objc func undo(_ sender: Any?) { controller?.undo(sender) }
    @objc func redo(_ sender: Any?) { controller?.redo(sender) }
    @objc func delete(_ sender: Any?) { controller?.delete(sender) }
    @objc func zoomIn(_ sender: Any?) { controller?.zoomIn(sender) }
    @objc func zoomOut(_ sender: Any?) { controller?.zoomOut(sender) }
    @objc func zoomToFit(_ sender: Any?) { controller?.zoomToFit(sender) }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        controller?.validateMenuItem(menuItem) ?? false
    }
}

/// One timeline window (§5.2): preview, transport bar, lanes, status line and inspector, in NightChrome's dark
/// appearance. Every rule is the session's; this draws and forwards input. Answers the main menu's Undo, Redo,
/// Delete, Zoom In, Zoom Out and Zoom to Fit through the responder chain as the window's delegate.
@MainActor
final class TimelineWindowController: NSObject, TimelineWindow, NSWindowDelegate, NSMenuItemValidation {
    let session: TimelineSession
    let window: NSWindow
    let content = TimelineContentView()
    let preview: PreviewView
    let lanes: LanesView
    let chrome = TimelineChromeModel()
    private let filmstrip: FilmstripLoader
    private let log: @MainActor (String) -> Void
    private weak var windows: TimelineWindows?
    private var sheet: NSWindow?
    private(set) var sheetState: ExportSheetState?
    private var closeAllowed = false
    private var closeTask: Task<Void, Never>?
    private var didShow = false

    static let autosaveName = "Timeline"

    init(
        session: TimelineSession, hooks: PreviewHooks, windows: TimelineWindows,
        log: @escaping @MainActor (String) -> Void
    ) {
        self.session = session
        self.windows = windows
        self.log = log
        filmstrip = FilmstripLoader(movie: session.item.fileURL, height: CGFloat(TimelineWindowLayout.videoLaneHeight))
        preview = PreviewView(session: session, hooks: hooks)
        lanes = LanesView(session: session, filmstrip: filmstrip)
        let size = TimelineWindowLayout.defaultSize
        window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: size.width, height: size.height),
            styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        super.init()
        preview.log = log
        let chrome = chrome
        let content = content
        // Weak: the views hold this closure, and the content holds the views (final review of #47, I1).
        let commitField: @MainActor () -> Void = { [weak window, weak chrome, weak content] in
            chrome?.commitDraft()
            if let content { window?.makeFirstResponder(content) }
        }
        preview.willInteract = commitField
        lanes.willInteract = commitField
        chrome.session = session
        chrome.onExport = { [weak self] in self?.showExportSheet() }

        let transport = NSHostingView(rootView: TimelineTransportBar(model: chrome))
        let inspector = NSHostingView(rootView: TimelineInspectorView(model: chrome))
        content.controller = self
        content.wantsLayer = true
        content.layer?.backgroundColor = NSColor(srgbRed: 0.106, green: 0.122, blue: 0.161, alpha: 1).cgColor
        for view in [preview, transport, lanes, inspector] as [NSView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        let lanesHeight = CGFloat(TimelineWindowLayout.lanesHeight)
        let bottomHeight = CGFloat(TimelineWindowLayout.statusHeight + TimelineWindowLayout.inspectorHeight)
        NSLayoutConstraint.activate([
            preview.topAnchor.constraint(equalTo: content.topAnchor),
            preview.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            preview.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            transport.topAnchor.constraint(equalTo: preview.bottomAnchor),
            transport.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            transport.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            transport.heightAnchor.constraint(equalToConstant: CGFloat(TimelineWindowLayout.transportHeight)),
            lanes.topAnchor.constraint(equalTo: transport.bottomAnchor),
            lanes.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            lanes.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            lanes.heightAnchor.constraint(equalToConstant: lanesHeight),
            inspector.topAnchor.constraint(equalTo: lanes.bottomAnchor),
            inspector.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            inspector.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            inspector.heightAnchor.constraint(equalToConstant: bottomHeight),
            inspector.bottomAnchor.constraint(equalTo: content.bottomAnchor),
        ])
        window.contentView = content
        window.appearance = NSAppearance(named: .darkAqua)
        window.title = session.fileName
        window.representedURL = session.item.fileURL
        window.tabbingMode = .disallowed
        window.isReleasedWhenClosed = false
        let minimum = TimelineWindowLayout.minimumSize
        window.contentMinSize = NSSize(width: minimum.width, height: minimum.height)
        window.delegate = self
        chrome.refresh(from: session)
    }

    // MARK: TimelineWindow

    func show() {
        windows?.activate()
        if !window.setFrameUsingName(Self.autosaveName) { window.center() }
        window.setFrameAutosaveName(Self.autosaveName)
        window.makeKeyAndOrderFront(nil)
        window.makeFirstResponder(content)
        didShow = true
    }

    func bringForward() {
        windows?.activate()
        window.makeKeyAndOrderFront(nil)
    }

    func close() {
        closeAllowed = true
        endSheet()
        if let attached = window.attachedSheet { window.endSheet(attached) }
        window.close()
    }

    func stateChanged() {
        window.title = session.fileName
        window.representedURL = session.item.fileURL
        chrome.refresh(from: session)
        lanes.refresh()
        preview.sync()
        if let sheetState {
            if let progress = session.exportProgress {
                sheetState.progress = progress
            } else if sheetState.progress != nil {
                endSheet()
            }
        }
    }

    func updatePreview(_ composer: any FrameComposing) {
        preview.apply(composer)
    }

    func showAlert(title: String, message: String) {
        endSheet()
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: TimelineStrings.ok)
        alert.beginSheetModal(for: window)
    }

    func beep() { NSSound.beep() }

    func confirmStopExport() async -> Bool {
        endSheet()
        let alert = Self.stopAlert()
        let response = await withCheckedContinuation { continuation in
            alert.beginSheetModal(for: window) { continuation.resume(returning: $0) }
        }
        let stop = response == .alertSecondButtonReturn
        // Keep Exporting: the progress sheet comes back (final review of #47, M2).
        if !stop, session.isExporting, !session.isClosed { showExportSheet() }
        return stop
    }

    /// `Stop the export?` / `The export in progress will be cancelled.` / `Keep Exporting` (default), `Stop Export`.
    static func stopAlert() -> NSAlert {
        let alert = NSAlert()
        alert.messageText = TimelineStrings.stopExportTitle
        alert.informativeText = TimelineStrings.stopExportMessage
        alert.addButton(withTitle: TimelineStrings.keepExporting)
        alert.addButton(withTitle: TimelineStrings.stopExport)
        return alert
    }

    // MARK: Export sheet (§5.5)

    func showExportSheet() {
        guard sheet == nil else { return }
        // The export takes the document as it is: the caption field's text first (final review of #47, I2).
        chrome.commitDraft()
        let state = ExportSheetState(model: session.exportSheet())
        if let progress = session.exportProgress { state.progress = progress }
        state.onExport = { [weak self] choices in self?.session.export(choices) }
        state.onCancel = { [weak self] in
            guard let self else { return }
            if session.isExporting { session.cancelExport() }
            endSheet()
        }
        let sheetWindow = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 440, height: 260), styleMask: [.titled], backing: .buffered,
            defer: false)
        sheetWindow.contentView = NSHostingView(rootView: ExportSheetView(state: state))
        sheet = sheetWindow
        sheetState = state
        window.beginSheet(sheetWindow)
    }

    private func endSheet() {
        guard let sheet else { return }
        window.endSheet(sheet)
        self.sheet = nil
        sheetState = nil
    }

    // MARK: Keys (§5.2)

    /// True when the key was the window's.
    func handleKey(_ event: NSEvent) -> Bool {
        guard !chrome.isEditingCaption else { return false }
        let flags = event.modifierFlags.intersection([.shift, .command, .option, .control])
        let shift = flags == .shift
        guard flags.isEmpty || shift else { return false }
        switch event.keyCode {
        case 49: session.togglePlay()  // Space
        case 123:  // ←
            if shift { session.stepSeconds(-1) } else { session.stepFrames(-1) }
        case 124:  // →
            if shift { session.stepSeconds(1) } else { session.stepFrames(1) }
        case 51, 117: session.deleteSelection()  // ⌫, Delete
        case 53: session.select(nil)  // Esc
        default:
            guard !shift else { return false }
            switch event.charactersIgnoringModifiers?.lowercased() {
            case "i": session.setTrimStartAtPlayhead()
            case "o": session.setTrimEndAtPlayhead()
            case "z": session.addZoomAtPlayhead()
            case "c":
                chrome.addCaptionAndFocus()
            default: return false
            }
        }
        return true
    }

    // MARK: Main menu (responder chain)

    @objc func undo(_ sender: Any?) { session.undo() }
    @objc func redo(_ sender: Any?) { session.redo() }
    @objc func delete(_ sender: Any?) { session.deleteSelection() }
    @objc func zoomIn(_ sender: Any?) { lanes.zoomIn() }
    @objc func zoomOut(_ sender: Any?) { lanes.zoomOut() }
    @objc func zoomToFit(_ sender: Any?) { lanes.zoomToFit() }

    func validateMenuItem(_ menuItem: NSMenuItem) -> Bool {
        switch menuItem.action {
        case #selector(undo(_:)): session.canUndo
        case #selector(redo(_:)): session.canRedo
        case #selector(delete(_:)): session.selection != nil
        case #selector(zoomIn(_:)), #selector(zoomOut(_:)), #selector(zoomToFit(_:)): true
        default: true
        }
    }

    // MARK: NSWindowDelegate

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        chrome.commitDraft()
        if closeAllowed || !session.isExporting { return true }
        guard closeTask == nil else { return false }
        closeTask = Task { [weak self] in
            guard let self else { return }
            let allowed = await session.shouldClose()
            closeTask = nil
            if allowed {
                closeAllowed = true
                window.close()
            }
        }
        return false
    }

    func windowWillClose(_ notification: Notification) {
        // The caption field's text first: the close applies L19 to an empty caption (claude-review on #47).
        chrome.commitDraft()
        endSheet()
        filmstrip.cancel()
        preview.tearDown()
        session.windowDidClose()
    }

    var hasShown: Bool { didShow }
}

/// The timeline's windows and app-level prompts (§5.1, §5.9): builds a `TimelineWindowController` per session for
/// `TimelineSessions`, and shows its app-modal alerts and the GIF panel.
@MainActor
final class TimelineWindows: TimelineAppPresenter {
    let sessions: TimelineSessions
    private let hooks: PreviewHooks
    private let log: @MainActor (String) -> Void

    init(sessions: TimelineSessions, hooks: PreviewHooks, log: @escaping @MainActor (String) -> Void) {
        self.sessions = sessions
        self.hooks = hooks
        self.log = log
        sessions.presenter = self
        // `TimelineSessions` keeps each window until its session closes; this object lives as long as the app.
        sessions.makeWindow = { [unowned self] session in
            TimelineWindowController(session: session, hooks: hooks, windows: self, log: log)
        }
    }

    /// The open window on a capture.
    func controller(for id: CaptureID) -> TimelineWindowController? {
        sessions.session(id)?.window as? TimelineWindowController
    }

    func activate() { NSApp.activate() }

    func showAppAlert(title: String, message: String) {
        activate()
        let alert = NSAlert()
        alert.messageText = title
        alert.informativeText = message
        alert.addButton(withTitle: TimelineStrings.ok)
        alert.runModal()
    }

    func confirmStopExportForQuit() async -> Bool {
        activate()
        return TimelineWindowController.stopAlert().runModal() == .alertSecondButtonReturn
    }

    func showGifPanel(title: String, summary: String, cancel: @escaping @MainActor () -> Void) -> any GifExportPanel {
        GifExportPanelController(title: title, summary: summary, cancel: cancel)
    }
}
