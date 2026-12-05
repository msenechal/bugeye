import BugeyeCore
import BugeyeFeatures

/// The timeline's registrations (spec §5.1, §5.9, contracts N33): Quick Access `Edit` on recordings (primary) and
/// ⋯ → `Export GIF…` (order 850). Added to `TimelineWiring.modules` by the wiring PR only.
public struct TimelineModule: FeatureModule {
    public static let editActionID = "timeline.edit"
    public static let exportGifActionID = "timeline.exportGif"
    /// The `CaptureEvent.origin` of exports and of the window's `editingStarted` / `editingEnded` (contracts §6).
    public static let origin = "timeline"

    public init() {}

    public var id: String { Self.origin }

    public func quickAccessActions() -> [QuickAccessActionSpec] {
        [
            QuickAccessActionSpec(
                id: Self.editActionID, title: TimelineStrings.edit, order: 0, placement: .primary,
                kinds: [.recording]),
            QuickAccessActionSpec(
                id: Self.exportGifActionID, title: TimelineStrings.exportGifAction, order: 850, placement: .menu,
                kinds: [.recording]),
        ]
    }
}
