import BugeyeCore
import BugeyeTestSupport
import Foundation
import Testing

@testable import TextCore

@Suite struct TextMapErrorTests {
    @Test func descriptionsNeverNameTheFile() {
        let id = CaptureID()
        let url = URL(fileURLWithPath: "/Users/me/Desktop/Secret plan.png")
        #expect(TextMapError.timedOut(strip: 2).description == "timed out on strip 2")
        #expect(TextMapError.unreadable(url).description == "unreadable")
        #expect(TextMapError.recognitionFailed("boom").description == "recognition failed: boom")
        #expect(TextMapError.captureGone(id).description == "capture gone")
        #expect(TextMapError.changedWhileReading(id).description == "changed while reading")
        #expect(!String(describing: TextMapError.unreadable(url)).contains("Secret"))
    }
}

@Suite struct TextMapErrorPrivacyTests {
    @Test func aRecogniserErrorsOwnTextNeverReachesTheLogLine() async throws {
        // claude-review on #15: an error's description can carry a path or recognised text; logs keep only its kind.
        let text = FakeTextReader(steps: [.failure("could not read /Users/me/Desktop/Secret plan.png: 'hunter2'")])
        let image = try PixelBuffer(width: 4, height: 4, fill: RGBA8(red: 0, green: 0, blue: 0))
        do {
            _ = try await TextMapReader(reader: text, files: FakeImageFileReader()).read(
                .buffer(image), pixelsPerPoint: 2)
            Issue.record("expected a failure")
        } catch let error as TextMapError {
            let line = TextLogLine.failed(id: CaptureID(), error: error).description
            #expect(line.contains("recognition failed: FakeFailure"))
            #expect(!line.contains("Secret"))
            #expect(!line.contains("hunter2"))
            #expect(!line.contains("/Users"))
        }
    }
}
