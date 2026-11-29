import AppKit
import BugeyeCore
import CaptureCore
import CoreGraphics
import Foundation
import MacAdapters
import Testing

/// The user's ruling of 29 Nov 2026: tests that need what GitHub's hosted Macs lack gate on a one-time capability
/// probe. Without Screen Recording they report as not run, with this reason, never as passed; on the user's Mac (the
/// Mac batch, Capture §9.4.1–9.4.2) they run in full.
enum ScreenRecordingProbe {
    /// Asked once per test run; `CGPreflightScreenCaptureAccess` never prompts.
    static let granted: Bool = CGPreflightScreenCaptureAccess()
    static let reason: Comment =
        "Not run: Screen Recording isn't granted to this process (hosted CI can't grant it). Runs in the Mac batch."
}

@Suite(.enabled(if: ScreenRecordingProbe.granted, ScreenRecordingProbe.reason), .serialized)
struct ScreenRecordingAdapterTests {
    @Test func aRealFreezeTakesEveryDisplayAtItsFullScale() async throws {
        let source = ScreenCaptureKitSource()
        let displays = try await source.displays()
        let frozen = try await source.freeze(displays: nil)
        #expect(Set(frozen.map(\.display.id)) == Set(displays.map(\.id)))
        for frame in frozen {
            // The image is the display at its own scale: 2× on the Retina screen, 1× on the external monitor.
            let expected = frame.display.frame.width * frame.display.scale
            #expect(abs(Double(frame.image.pixelWidth) - expected) <= 1, "display \(frame.display.id.rawValue)")
        }
        // All frames of one freeze were taken together (C10).
        let times = frozen.map(\.time)
        #expect((times.max()!.timeIntervalSince(times.min()!)) < 1)
    }

    @Test func aFreezeOfOneDisplayTakesOnlyThatDisplay() async throws {
        let source = ScreenCaptureKitSource()
        let first = try #require(try await source.displays().first)
        let frozen = try await source.freeze(displays: [first.id])
        #expect(frozen.map(\.display.id) == [first.id])
    }

    @MainActor
    @Test func aWindowIsCapturedAtFullScaleWithItsShadowOnTransparency() async throws {
        let window = NSWindow(
            contentRect: NSRect(x: 200, y: 200, width: 400, height: 300), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.isReleasedWhenClosed = false
        window.backgroundColor = .systemRed
        window.orderFrontRegardless()
        defer { window.close() }
        let id = WindowID(UInt32(window.windowNumber))
        let scale = Double(window.screen?.backingScaleFactor ?? 2)
        let size = Size2D(width: window.frame.width, height: window.frame.height)
        // The window server lists a new window shortly after it's ordered in.
        var image: CapturedImage?
        for _ in 0..<20 where image == nil {
            image = await Self.captureAtFullScale(id, size: size, scale: scale)
            if image == nil { try await Task.sleep(for: .milliseconds(100)) }
        }
        let captured = try #require(image)
        let pixels = try #require(ImageIOPipeline().pixelBuffer(captured))
        let body = try #require(WindowShadow.body(in: pixels))
        // design/02 §2.5: the body within 2 px of full scale, the shadow around it, a transparent background.
        #expect(abs(body.raw.width - size.width * scale) <= 2)
        #expect(captured.pixelWidth > Int(body.raw.width))
        #expect(pixels.pixel(x: 0, y: 0)?.alpha == 0)
    }

    /// Off the main actor: the capture closures stay in one isolation region.
    nonisolated static func captureAtFullScale(_ id: WindowID, size: Size2D, scale: Double) async -> CapturedImage? {
        let source = ScreenCaptureKitSource()
        let pipeline = ImageIOPipeline()
        return try? await WindowShadow.atFullScale(
            windowSize: size, scale: scale, capture: { try await source.captureWindow(id, pixelSize: $0) },
            measure: { pipeline.pixelBuffer($0) })
    }
}
