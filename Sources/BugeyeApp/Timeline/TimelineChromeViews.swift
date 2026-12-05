import BugeyeCore
import RecordingCore
import SwiftUI

/// What the transport bar, the status line and the inspector show, refreshed from the session on every change
/// (§5.2). Actions go straight back to the session.
@MainActor @Observable
final class TimelineChromeModel {
    enum Inspector: Equatable {
        case none
        case zoom(choices: [Double], scale: Double, follows: Bool, range: String)
        case caption(id: UUID, text: String, range: String)
    }

    var isPlaying = false
    var time = ""
    var statusLine = ""
    var inspector = Inspector.none
    var canReplanZoom = true
    var canRedoCaptions = true
    /// The caption field is being edited: the window's keys go to it (§5.2 Keys).
    var isEditingCaption = false
    /// Set by Add Caption: the field takes focus.
    var focusCaptionField = 0

    /// The caption field's text, kept as it is typed, so any click elsewhere commits it first (claude-review on #47).
    @ObservationIgnored var draft: (id: UUID, text: String, original: String)?
    @ObservationIgnored weak var session: TimelineSession?

    /// Add Caption; the field takes focus only when a caption was added (final review of #47, M5).
    func addCaptionAndFocus() {
        commitDraft()
        let before = session?.selectedCaption?.id
        session?.addCaptionAtPlayhead()
        if let added = session?.selectedCaption?.id, added != before { focusCaptionField += 1 }
    }

    /// Commits the caption field's text to the caption it was typed for, before the selection changes.
    func commitDraft() {
        guard let current = draft, current.text != current.original else { return }
        draft?.original = current.text
        session?.commitCaptionText(current.text, for: current.id)
    }
    @ObservationIgnored var onExport: (@MainActor () -> Void)?

    func refresh(from session: TimelineSession) {
        isPlaying = session.isPlaying
        time = session.transportTime
        statusLine = session.statusLine
        canReplanZoom = session.canReplanZoom
        canRedoCaptions = session.canRedoCaptions
        if let zoom = session.selectedZoom {
            inspector = .zoom(
                choices: session.document.geometry.zoomChoices, scale: zoom.scale, follows: zoom.followsPointer,
                range: TimelineStrings.range(zoom.range))
        } else if let cue = session.selectedCaption {
            inspector = .caption(id: cue.id, text: cue.text, range: TimelineStrings.range(cue.range))
        } else {
            inspector = .none
        }
    }
}

/// Play/pause, the clock, Add Zoom, Add Caption, ⋯ and Export… (§5.2), 40 pt.
struct TimelineTransportBar: View {
    @Bindable var model: TimelineChromeModel

    var body: some View {
        HStack(spacing: 8) {
            Button {
                model.session?.togglePlay()
            } label: {
                Image(systemName: model.isPlaying ? "pause.fill" : "play.fill").frame(width: 18)
            }
            .buttonStyle(NightButtonStyle())
            .help(model.isPlaying ? TimelineStrings.pauseTooltip : TimelineStrings.playTooltip)
            Text(model.time).font(.system(size: 12).monospacedDigit())
            Spacer(minLength: 8)
            Button(TimelineStrings.addZoom) { model.session?.addZoomAtPlayhead() }
                .buttonStyle(NightButtonStyle())
                .help(TimelineStrings.addZoomTooltip)
            Button(TimelineStrings.addCaption) { model.addCaptionAndFocus() }
                .buttonStyle(NightButtonStyle())
                .help(TimelineStrings.addCaptionTooltip)
            Menu {
                Button(TimelineStrings.replanZoom) { model.session?.replanZoom() }.disabled(!model.canReplanZoom)
                Button(TimelineStrings.removeAllZooms) { model.session?.removeAllZooms() }
                Divider()
                Button(TimelineStrings.redoCaptions) { model.session?.redoCaptions() }.disabled(!model.canRedoCaptions)
                Button(TimelineStrings.removeAllCaptions) { model.session?.removeAllCaptions() }
                Divider()
                Button(TimelineStrings.resetTrim) { model.session?.resetTrim() }
            } label: {
                Text(TimelineStrings.more)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize()
            .help(TimelineStrings.moreTooltip)
            Button(TimelineStrings.export) { model.onExport?() }
                .buttonStyle(NightButtonStyle(accent: true))
                .help(TimelineStrings.exportTooltip)
        }
        .padding(.horizontal, 10)
        .frame(height: TimelineWindowLayout.transportHeight)
        .environment(\.colorScheme, .dark)
    }
}

/// The status line (18 pt) and the inspector (64 pt).
struct TimelineInspectorView: View {
    @Bindable var model: TimelineChromeModel
    @State private var draft = ""
    @FocusState private var fieldFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(model.statusLine)
                .font(.system(size: 11))
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.tail)
                .padding(.horizontal, 10)
                .frame(
                    maxWidth: .infinity, minHeight: TimelineWindowLayout.statusHeight,
                    maxHeight: TimelineWindowLayout.statusHeight, alignment: .leading)
            inspector
                .padding(.horizontal, 10)
                .frame(
                    maxWidth: .infinity, minHeight: TimelineWindowLayout.inspectorHeight,
                    maxHeight: TimelineWindowLayout.inspectorHeight, alignment: .leading)
        }
        .environment(\.colorScheme, .dark)
        .onChange(of: model.focusCaptionField) { _, _ in fieldFocused = true }
        .onChange(of: fieldFocused) { _, focused in
            model.isEditingCaption = focused
            if !focused { commit() }
        }
    }

    @ViewBuilder private var inspector: some View {
        switch model.inspector {
        case .none:
            Text(TimelineStrings.inspectorNone).font(.system(size: 12)).foregroundStyle(.secondary)
        case .zoom(let choices, let scale, let follows, let range):
            HStack(spacing: 12) {
                Text(TimelineStrings.inspectorZoom).font(.system(size: 12, weight: .semibold))
                Picker("", selection: Binding(get: { scale }, set: { model.session?.setZoomScale($0) })) {
                    ForEach(choices, id: \.self) { choice in
                        Text(TimelineStrings.zoomLabel(scale: choice, followsPointer: false)).tag(choice)
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .fixedSize()
                Toggle(
                    TimelineStrings.followPointer,
                    isOn: Binding(get: { follows }, set: { model.session?.setZoomFollowsPointer($0) }))
                Text(range).font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
                Text(TimelineStrings.zoomHint).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                Spacer(minLength: 0)
                Button(TimelineStrings.delete) { model.session?.deleteSelection() }.buttonStyle(NightButtonStyle())
            }
        case .caption(let id, let text, let range):
            HStack(spacing: 12) {
                TextField(TimelineStrings.captionPlaceholder, text: $draft)
                    .textFieldStyle(.roundedBorder)
                    .focused($fieldFocused)
                    .onSubmit { commit() }
                    .onChange(of: draft) { _, value in
                        let single = value.replacingOccurrences(of: "\n", with: " ")
                        let limited = String(single.prefix(CaptionCue.maxCharacters))
                        if limited != value { draft = limited }
                        model.draft?.text = limited
                    }
                    .onAppear { load(id: id, text: text) }
                    .onDisappear { commit() }
                    .onChange(of: id) { _, newID in
                        commit()
                        load(id: newID, text: text)
                    }
                    .onChange(of: text) { _, newText in
                        // Undo, redo or a caption result changed it: show it unless you are typing (final review
                        // of #47, I5).
                        if !fieldFocused { load(id: id, text: newText) }
                    }
                Text(TimelineStrings.captionCounter(draft.count))
                    .font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
                Text(range).font(.system(size: 11).monospacedDigit()).foregroundStyle(.secondary)
                Button(TimelineStrings.delete) { model.session?.deleteSelection() }.buttonStyle(NightButtonStyle())
            }
        }
    }

    private func load(id: UUID, text: String) {
        draft = text
        model.draft = (id, text, text)
    }

    /// Return, the field ending editing, or another caption selected (§5.4): for the caption it was typed for.
    private func commit() {
        model.commitDraft()
    }
}
