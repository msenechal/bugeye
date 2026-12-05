import BugeyeFeatures

/// Captions' registration (captions §4): the Captions pane, section order 35, after Recording. Added to
/// `CaptionsWiring.modules` by the wiring PR only.
public struct CaptionsModule: FeatureModule {
    public init() {}

    public var id: String { "captions" }

    public func settingsSection() -> SettingsSectionSpec? {
        SettingsSectionSpec(id: id, title: CaptionStrings.paneTitle, order: 35)
    }
}
