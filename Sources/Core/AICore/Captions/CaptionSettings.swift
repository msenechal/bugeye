import BugeyeCore

/// Which engine cleans the captions up (captions §4).
public enum CaptionCleanupEngine: String, Hashable, Sendable, CaseIterable {
    case onDevice, claude
}

/// The Captions pane's settings (captions §4). Invalid values fall back to the defaults; `claude` without
/// `claudeAgreed` is treated as `onDevice` (S9).
public struct CaptionSettings: Hashable, Sendable {
    public enum Key {
        public static let cleanup = "captions.cleanup"
        public static let describeActions = "captions.describeActions"
        /// Hidden.
        public static let claudeAgreed = "captions.claudeAgreed"
    }

    /// The stored choice (`onDevice` when missing or invalid).
    public var cleanup: CaptionCleanupEngine
    public var describeActions: Bool
    public var claudeAgreed: Bool

    public init(cleanup: CaptionCleanupEngine = .onDevice, describeActions: Bool = true, claudeAgreed: Bool = false) {
        self.cleanup = cleanup
        self.describeActions = describeActions
        self.claudeAgreed = claudeAgreed
    }

    /// The engine the pipeline uses: `claude` only with consent (S9).
    public var engine: CaptionCleanupEngine { cleanup == .claude && claudeAgreed ? .claude : .onDevice }

    public static func load(from store: any SettingsStore) -> CaptionSettings {
        var settings = CaptionSettings()
        if case .string(let raw)? = store.value(forKey: Key.cleanup), let engine = CaptionCleanupEngine(rawValue: raw) {
            settings.cleanup = engine
        }
        if case .bool(let value)? = store.value(forKey: Key.describeActions) { settings.describeActions = value }
        if case .bool(let value)? = store.value(forKey: Key.claudeAgreed) { settings.claudeAgreed = value }
        return settings
    }
}
