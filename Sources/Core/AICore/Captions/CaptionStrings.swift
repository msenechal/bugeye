import BugeyeCore

/// Every user-visible string of the Captions pane and its alert (captions §4), character for character.
public enum CaptionStrings {
    public static let paneTitle = "Captions"
    public static let pickerLabel = "Clean up captions with"
    public static let onDeviceOption = "This Mac"
    public static let onDeviceNote = "Uses Apple Intelligence on this Mac. Nothing leaves your Mac."
    public static let claudeOption = "Claude"
    public static let claudeNote =
        "Sends the transcript text, and on-screen words that match it, to Claude after removing anything that looks like a secret. Audio and video never leave your Mac. Uses the key in the AI pane; without it, offline, or if Claude declines, this Mac cleans them up instead."

    public static let speechLabel = "English speech model"
    public static let speechInstalled = "Installed"
    public static let speechNeedsDownload = "Not downloaded yet. It downloads the first time captions are made."
    public static let downloadNow = "Download Now"
    public static func speechDownloading(percent: Int) -> String { "Downloading… \(percent) %" }
    public static let speechDownloadFailed = "Couldn't download it. Check your connection and try again."
    public static let speechUnsupported = "This Mac can't transcribe speech."

    public static let describeActionsToggle = "Describe clicks and shortcuts when a recording has no speech"

    public static let alertTitle = "Clean up captions with Claude?"
    public static let alertBody =
        "When you open a recording in the timeline, Bugeye will send its transcript text, and on-screen words that match it, to Claude. It removes anything that looks like a secret first. Audio and video never leave your Mac."
    public static let alertConfirm = "Use Claude"
    public static let alertCancel = "Cancel"
}

/// The Apple Intelligence line of the pane, shown for both options (captions §4, S19).
public enum AppleIntelligenceStatus: Hashable, Sendable, CaseIterable {
    case ready, off, notSupported, notReady

    /// From the on-device cleaner's availability (`failed` and `busy` don't come from availability; read as ready).
    public init(_ availability: CleanerAvailability) {
        switch availability {
        case .ready: self = .ready
        case .unavailable(.appleIntelligenceOff): self = .off
        case .unavailable(.notReady): self = .notReady
        case .unavailable(.notSupported): self = .notSupported
        case .unavailable(.failed), .unavailable(.busy): self = .ready
        }
    }

    public func message(for engine: CaptionCleanupEngine) -> String {
        switch (self, engine) {
        case (.ready, _):
            "Apple Intelligence is ready."
        case (.off, .onDevice):
            "Apple Intelligence is off, so captions stay the raw transcript. Turn it on in System Settings → Apple Intelligence & Siri."
        case (.notSupported, .onDevice):
            "This Mac can't run Apple Intelligence, so captions stay the raw transcript."
        case (.notReady, .onDevice):
            "Apple Intelligence is still getting ready; until then captions stay the raw transcript."
        case (.off, .claude):
            "Apple Intelligence is off, so captions stay the raw transcript if Claude can't clean them up. Turn it on in System Settings → Apple Intelligence & Siri."
        case (.notSupported, .claude):
            "This Mac can't run Apple Intelligence, so captions stay the raw transcript if Claude can't clean them up."
        case (.notReady, .claude):
            "Apple Intelligence is still getting ready; until then captions stay the raw transcript if Claude can't clean them up."
        }
    }
}
