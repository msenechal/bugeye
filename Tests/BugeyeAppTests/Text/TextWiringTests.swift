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
        // Slice 4 review M1: only a store fed by `context.captureEvents` knows the file moved, so asking with the
        // stale item still reads the new URL (Q3); an unwired store would read the old URL and fail `unreadable`.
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
        let result = try await services.maps.map(for: item)
        #expect(result.map.lines.map(\.text) == ["Save"])
        #expect(await services.maps.isCurrent(result.key))
    }
}
