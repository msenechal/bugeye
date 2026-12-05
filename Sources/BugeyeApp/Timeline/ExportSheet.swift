import AppKit
import BugeyeCore
import RecordingCore
import SwiftUI

/// The Export… sheet's state (§5.5): the choices while choosing, then the progress while exporting.
@MainActor @Observable
final class ExportSheetState {
    var model: ExportSheetModel
    var choices: ExportChoices
    /// Non-nil while exporting.
    var progress: Double?
    @ObservationIgnored var onExport: (@MainActor (ExportChoices) -> Void)?
    @ObservationIgnored var onCancel: (@MainActor () -> Void)?

    init(model: ExportSheetModel) {
        self.model = model
        choices = model.choices
    }
}

struct ExportSheetView: View {
    @Bindable var state: ExportSheetState

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(TimelineStrings.sheetTitle).font(.headline)
            if let progress = state.progress {
                ProgressView(value: min(max(progress, 0), 1))
                Text(TimelineStrings.exporting(progress)).font(.system(size: 12).monospacedDigit())
                HStack {
                    Spacer()
                    Button(TimelineStrings.cancel) { state.onCancel?() }.keyboardShortcut(.cancelAction)
                }
            } else {
                choices
            }
        }
        .padding(20)
        .frame(width: 440)
    }

    @ViewBuilder private var choices: some View {
        let disabled = state.model.captionsDisabled
        Picker(TimelineStrings.format, selection: $state.choices.format) {
            Text(TimelineStrings.mp4).tag(TimelineSettings.Format.mp4)
            Text(TimelineStrings.gif).tag(TimelineSettings.Format.gif)
        }
        .pickerStyle(.segmented)
        switch state.choices.format {
        case .mp4:
            Picker(
                TimelineStrings.captions,
                selection: Binding(
                    get: { disabled ? CaptionExport.off : state.choices.captionExport },
                    set: { state.choices.captionExport = $0 })
            ) {
                ForEach(CaptionExport.allCases, id: \.self) { Text(TimelineStrings.captionChoice($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            .disabled(disabled)
        case .gif:
            Picker(TimelineStrings.width, selection: $state.choices.gifWidth) {
                ForEach(GifWidth.allCases, id: \.self) { Text(TimelineStrings.widthChoice($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            Picker(TimelineStrings.frameRate, selection: $state.choices.gifFps) {
                ForEach(TimelineSettings.fpsChoices, id: \.self) { Text(TimelineStrings.fpsChoice($0)).tag($0) }
            }
            .pickerStyle(.segmented)
            Toggle(
                TimelineStrings.burnInCaptions,
                isOn: Binding(
                    get: { disabled ? false : state.choices.gifCaptions }, set: { state.choices.gifCaptions = $0 })
            )
            .disabled(disabled)
        }
        if disabled {
            Text(TimelineStrings.noCaptionsYet).font(.system(size: 11)).foregroundStyle(.secondary)
        }
        Text(state.model.summary(for: state.choices)).font(.system(size: 12).monospacedDigit())
            .foregroundStyle(.secondary)
        HStack {
            Spacer()
            Button(TimelineStrings.cancel) { state.onCancel?() }.keyboardShortcut(.cancelAction)
            Button(TimelineStrings.exportButton) { state.onExport?(state.choices) }.keyboardShortcut(.defaultAction)
        }
    }
}

/// Quick Access `Export GIF…`'s progress (§5.9): a small non-activating floating night panel that stays visible
/// when you switch apps and closes itself when the GIF is delivered.
@MainActor
final class GifExportPanelController: GifExportPanel {
    @MainActor @Observable
    final class State {
        var title: String
        var summary: String
        var progress: Double = 0
        init(title: String, summary: String) {
            self.title = title
            self.summary = summary
        }
    }

    let panel: NSPanel
    let state: State
    private let cancel: @MainActor () -> Void

    init(title: String, summary: String, cancel: @escaping @MainActor () -> Void) {
        state = State(title: title, summary: summary)
        self.cancel = cancel
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 120),
            styleMask: [.nonactivatingPanel, .borderless], backing: .buffered, defer: false)
        panel.level = .floating
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let state = state
        panel.contentView = NSHostingView(
            rootView: GifExportPanelView(state: state, cancel: { [weak self] in self?.cancelled() }))
        if let screen = NSScreen.main?.visibleFrame {
            panel.setFrameOrigin(NSPoint(x: screen.maxX - 340 - 20, y: screen.maxY - 120 - 20))
        }
        panel.orderFrontRegardless()
    }

    func setProgress(_ fraction: Double) { state.progress = fraction }

    func close() { panel.orderOut(nil) }

    /// The panel's Cancel.
    func cancelled() {
        panel.orderOut(nil)
        cancel()
    }
}

struct GifExportPanelView: View {
    let state: GifExportPanelController.State
    let cancel: @MainActor () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(state.title).font(.system(size: 12, weight: .semibold)).lineLimit(1).truncationMode(.middle)
            Text(state.summary).font(.system(size: 11).monospacedDigit()).opacity(0.7)
            ProgressView(value: min(max(state.progress, 0), 1))
            HStack {
                Text(TimelineStrings.exporting(state.progress)).font(.system(size: 11).monospacedDigit())
                Spacer()
                Button(TimelineStrings.cancel) { cancel() }.buttonStyle(NightButtonStyle())
            }
        }
        .padding(14)
        .frame(width: 340, height: 120)
        .nightPanel()
    }
}
