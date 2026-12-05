import AICore
import AppKit
import BugeyeCore
import SwiftUI

/// Settings → Captions (captions §4). Renders `CaptionsPaneModel`; every string is `CaptionStrings`'.
struct CaptionsPane: View {
    @State var model: CaptionsPaneModel
    var activate: @MainActor () -> Void = { NSApp.activate() }

    var body: some View {
        Form {
            Picker(CaptionStrings.pickerLabel, selection: engineBinding) {
                option(CaptionStrings.onDeviceOption, note: CaptionStrings.onDeviceNote).tag(
                    CaptionCleanupEngine.onDevice)
                option(CaptionStrings.claudeOption, note: CaptionStrings.claudeNote).tag(CaptionCleanupEngine.claude)
            }
            .pickerStyle(.radioGroup)
            if let line = model.appleIntelligenceLine {
                Text(line).font(.footnote).foregroundStyle(.secondary)
            }
            LabeledContent(CaptionStrings.speechLabel) {
                HStack {
                    if let speech = model.speech {
                        Text(speech.message).foregroundStyle(.secondary)
                        if speech.offersDownload {
                            Button(CaptionStrings.downloadNow) { Task { await model.downloadNow() } }
                        }
                    }
                }
            }
            Toggle(CaptionStrings.describeActionsToggle, isOn: describeActionsBinding)
        }
        .formStyle(.grouped)
        .task { await model.run() }
        .onChange(of: model.isAskingConsent) { _, asking in if asking { activate() } }
        .alert(CaptionStrings.alertTitle, isPresented: Self.consentBinding(model)) {
            Button(CaptionStrings.alertConfirm) { model.confirmClaude() }.keyboardShortcut(.defaultAction)
            Button(CaptionStrings.alertCancel, role: .cancel) { model.cancelClaude() }
        } message: {
            Text(CaptionStrings.alertBody)
        }
    }

    private func option(_ title: String, note: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
            Text(note).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private var engineBinding: Binding<CaptionCleanupEngine> {
        Binding(get: { model.engine }, set: { model.choose($0) })
    }

    private var describeActionsBinding: Binding<Bool> {
        Binding(get: { model.describeActions }, set: { model.setDescribeActions($0) })
    }

    /// The alert shows while the model asks; dismissing it any other way is `Cancel`.
    static func consentBinding(_ model: CaptionsPaneModel) -> Binding<Bool> {
        Binding(
            get: { model.isAskingConsent },
            set: { showing in if !showing, model.isAskingConsent { model.cancelClaude() } })
    }
}
