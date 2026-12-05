import BugeyeCore

/// The export sheet's remembered choices (spec §4, L11, L23), also what Quick Access `Export GIF…` uses (L20).
/// Invalid values fall back to the defaults.
public struct TimelineSettings: Hashable, Sendable {
    public enum Key {
        public static let exportFormat = "timeline.exportFormat"
        public static let captionExport = "timeline.captionExport"
        public static let gifCaptions = "timeline.gifCaptions"
        public static let gifWidth = "recording.gifWidth"
        public static let gifFps = "recording.gifFps"
    }

    public enum Format: String, Hashable, Sendable, CaseIterable { case mp4, gif }

    public static let fpsChoices = [10, 15, 24]

    /// Default `mp4`.
    public var exportFormat: Format
    /// Default `burnedIn` (contracts B7, L23).
    public var captionExport: CaptionExport
    /// Default false.
    public var gifCaptions: Bool
    /// Default 480.
    public var gifWidth: GifWidth
    /// Default 15; one of `fpsChoices`.
    public var gifFps: Int

    public init(
        exportFormat: Format = .mp4, captionExport: CaptionExport = .burnedIn, gifCaptions: Bool = false,
        gifWidth: GifWidth = .w480, gifFps: Int = 15
    ) {
        self.exportFormat = exportFormat
        self.captionExport = captionExport
        self.gifCaptions = gifCaptions
        self.gifWidth = gifWidth
        self.gifFps = gifFps
    }

    public static func load(from store: any SettingsStore) -> TimelineSettings {
        var settings = TimelineSettings()
        if case .string(let raw)? = store.value(forKey: Key.exportFormat), let format = Format(rawValue: raw) {
            settings.exportFormat = format
        }
        if case .string(let raw)? = store.value(forKey: Key.captionExport), let choice = CaptionExport(rawValue: raw) {
            settings.captionExport = choice
        }
        if case .bool(let value)? = store.value(forKey: Key.gifCaptions) { settings.gifCaptions = value }
        if case .int(let raw)? = store.value(forKey: Key.gifWidth), let width = GifWidth(rawValue: raw) {
            settings.gifWidth = width
        }
        if case .int(let fps)? = store.value(forKey: Key.gifFps), fpsChoices.contains(fps) { settings.gifFps = fps }
        return settings
    }

    public func save(to store: any SettingsStore) {
        store.setValue(.string(exportFormat.rawValue), forKey: Key.exportFormat)
        store.setValue(.string(captionExport.rawValue), forKey: Key.captionExport)
        store.setValue(.bool(gifCaptions), forKey: Key.gifCaptions)
        store.setValue(.int(gifWidth.rawValue), forKey: Key.gifWidth)
        store.setValue(.int(gifFps), forKey: Key.gifFps)
    }

    /// The GIF format these choices give; captions are burned in only when asked for and there are some (L24).
    public func gifFormat(hasCaptions: Bool) -> ExportFormat {
        .gif(width: gifWidth, fps: gifFps, burnCaptions: gifCaptions && hasCaptions)
    }
}
