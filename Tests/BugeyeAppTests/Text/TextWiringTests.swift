import BugeyeCore
import BugeyeFeatures
import BugeyeTestSupport
import Foundation
import MacAdapters
import Testing
import TextCore

@testable import BugeyeApp

@MainActor @Suite struct TextWiringTests {
    @Test func ocrHasNoModule() {
        #expect(TextWiring.modules.isEmpty)
    }

    @Test(.enabled(VisionCapability.reason) { await VisionCapability.shouldRun() })
    func installReadsFromTheContextsBus() async throws {
        // Slice 4 review M1: only a store fed by `context.captureEvents` reads the moved file and knows its new URL, so
        // asking with the stale item then answers from it (Q3); an unwired store never caches anything.
        let folder = try TempDirectory("text-wiring")
        defer { folder.remove() }
        let context = AppContext.testing(home: folder.url.path)
        let services = TextWiring.install(context)
        let drawn = try PipelineText.draw([("Save", 40, 40)], width: 300, height: 120)
        let first = folder.file("Screenshot.png")
        let image = try #require(PixelBufferImages.cgImage(drawn.image))
        try writeCGImage(image, to: first)
        let item = CaptureItem(
            id: CaptureID(), fileURL: first, isSaved: false, kind: .screenshot, createdAt: Date(), pixelsPerPoint: 2)
        context.captureEvents.publish(CaptureEvent(change: .created, item: item, origin: "capture"))
        var moved = item
        moved.fileURL = folder.file("Saved.png")
        try FileManager.default.moveItem(at: first, to: moved.fileURL)
        context.captureEvents.publish(
            CaptureEvent(change: .moved, item: moved, previousURL: first, origin: "editor"))
        // The bus reaches the store through a stream (TextServices), so wait until the events have been handled:
        // a cached map can only come from them, here from the background read the `moved` event queues at the new
        // URL (claude-review on #15). Bounded, so a broken wiring fails instead of hanging.
        var cached = await services.maps.cached(item.id)
        for _ in 0..<500 where cached == nil {
            try await Task.sleep(for: .milliseconds(10))
            cached = await services.maps.cached(item.id)
        }
        try #require(cached != nil, "the store never saw the bus's events")
        let result = try await services.maps.map(for: item)
        #expect(result.map.lines.map(\.text) == ["Save"])
        #expect(await services.maps.isCurrent(result.key))
    }
}
