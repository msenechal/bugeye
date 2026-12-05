import BugeyeCore
import BugeyeTestSupport
import Foundation
import Testing

@testable import MacAdapters

@Suite struct MovieScreenTextTests {
    /// Gated on Vision, like the OCR epic's tests (`VisionCapability`).
    @Test(.enabled(VisionCapability.reason) { await VisionCapability.shouldRun() })
    func readsTheWordsOnScreen() async throws {
        let dir = try TempDirectory()
        defer { dir.remove() }
        let url = dir.file("screen.mov")
        let drawn = try DrawnText.draw([("Open Neo4j Browser", 40, 40)], width: 800, height: 160)
        try await SpeechFixtures.movie(url, showing: drawn.image)
        let lines = await MovieScreenText().lines(movie: url, times: [0.5, 1.5])
        #expect(lines.contains("Open Neo4j Browser"), "\(lines)")
    }

    @Test func dropsLowConfidenceLinesAndStopsWhenCancelled() async throws {
        let dir = try TempDirectory()
        defer { dir.remove() }
        let url = dir.file("blank.mov")
        let image = try PixelBuffer(width: 64, height: 64, fill: RGBA8(red: 255, green: 255, blue: 255))
        try await SpeechFixtures.movie(url, showing: image, seconds: 1)
        let reader = FakeTextReader(lines: [
            OCRLine(text: "GitHub", bounds: Rect2D(x: 0, y: 0, width: 10, height: 10), confidence: 0.9),
            OCRLine(text: "noise", bounds: Rect2D(x: 0, y: 0, width: 10, height: 10), confidence: 0.3),
        ])
        #expect(await MovieScreenText(reader: reader).lines(movie: url, times: [0.2, 0.7]) == ["GitHub", "GitHub"])
        let task = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await MovieScreenText(reader: reader).lines(movie: url, times: [0.2])
        }
        #expect(await task.value == [])
    }
}
