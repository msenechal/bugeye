import BugeyeCore
import BugeyeFeatures

/// The captions epic's wiring (Wave 2 contracts §4.7): empty until its last PR (Wave 1 K7), then the Captions pane and
/// the caption pipeline. Captions-owned after the contracts merge.
@MainActor
enum CaptionsWiring {
    static let modules: [any FeatureModule] = []

    /// Returns the caption pipeline the timeline uses.
    static func install(_ context: AppContext) -> any CaptionPreparing { UnavailableCaptions() }
}
