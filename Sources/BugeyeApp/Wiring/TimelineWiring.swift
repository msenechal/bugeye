import BugeyeCore
import BugeyeFeatures

/// The timeline epic's wiring (Wave 2 contracts §4.7). Timeline-owned after the contracts merge.
@MainActor
enum TimelineWiring {
    static let modules: [any FeatureModule] = []

    /// After its wiring PR: the window, Quick Access `Edit` and `Export GIF…` (N33), the opener.
    static func install(_ context: AppContext, captions: any CaptionPreparing) {}
}
