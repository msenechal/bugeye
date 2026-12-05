@preconcurrency import AVFoundation
import BugeyeCore
import Foundation
import RecordingCore

/// The timeline window's live preview (export X5, §5.2): an `AVPlayerItem` whose frames `FrameCompositor` draws.
/// The window owns the player, the play range (the trim) and when to rebuild.
@MainActor
enum PreviewComposition {
    /// The latest `update` per item: an older one that finishes later doesn't replace a newer composition.
    private static var latestUpdate: [ObjectIdentifier: Int] = [:]
    private static var updates = 0

    /// A player item for `source` whose frames are drawn by `composer` at `composer.outputSize`.
    static func playerItem(source: URL, composer: any FrameComposing) async throws(ExportError) -> AVPlayerItem {
        let asset = AVURLAsset(url: source)
        let composition = try await CompositionBuilder.videoComposition(
            asset: asset, composer: composer, isPreview: true)
        let item = AVPlayerItem(asset: asset)
        item.videoComposition = composition
        return item
    }

    /// Replaces the item's video composition (same item, playhead and rate kept). When a newer `update` of the same
    /// item has started meanwhile, this one changes nothing and returns without an error: the newer call owns the
    /// item's composition, and its caller sees its result, error included (claude-review on #42).
    static func update(_ item: AVPlayerItem, composer: any FrameComposing) async throws(ExportError) {
        let key = ObjectIdentifier(item)
        updates += 1
        let mine = updates
        latestUpdate[key] = mine
        defer {
            if latestUpdate[key] == mine { latestUpdate[key] = nil }
        }
        let composition = try await CompositionBuilder.videoComposition(
            asset: item.asset, composer: composer, isPreview: true)
        guard latestUpdate[key] == mine else { return }
        item.videoComposition = composition
    }

    /// The render size for a view: `viewPixels` fitted to the source's aspect, never larger than `source`, even.
    static func renderSize(viewPixels: Size2D, source: Size2D) -> Size2D {
        ExportBudget.previewSize(viewPixels: viewPixels, source: source)
    }
}
