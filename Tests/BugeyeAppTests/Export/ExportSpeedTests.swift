@preconcurrency import AVFoundation
import BugeyeCore
import BugeyeTestSupport
import CoreVideo
import Foundation
import Testing

@testable import BugeyeApp

/// The X6 speed bars (export spec X6, §7, plan P7): measured and printed on every run (the ledger keeps the hosted
/// runner's numbers); asserted only with `BUGEYE_REQUIRE_ENCODER=1`, which the timeline's Mac batch sets, because a
/// hosted VM's speed says nothing about the user's Mac.
@Suite(.serialized) struct ExportSpeedTests {
    private static var asserting: Bool { ProbeOverride.encoder.isForced() }

    private static func milliseconds(_ duration: Duration) -> Double {
        Double(duration.components.seconds) * 1000 + Double(duration.components.attoseconds) / 1e15
    }

    /// A 2560 × 1440 frame composed into a 1280 × 720 preview in ≤ 15 ms (median of 60 after 5 warm-up frames).
    @Test func aPreviewFrameOf2560x1440Into1280x720() throws {
        let source = try FrameSampling.bgraBuffer(
            width: 2560, height: 1440, fill: RGBA8(red: 90, green: 120, blue: 200))
        let output = try FrameSampling.bgraBuffer(width: 1280, height: 720, fill: RGBA8(red: 0, green: 0, blue: 0))
        let composer = CaptionBandComposer(outputSize: Size2D(width: 1280, height: 720))
        var times: [Double] = []
        for index in 0..<65 {
            let start = ContinuousClock.now
            let image = try #require(FrameSourceImages.cgImage(source))
            let list = composer.displayList(at: index.isMultiple(of: 2) ? 1.5 : 0.5)
            #expect(FrameCompositor.compose(source: image, list: list, into: output))
            if index >= 5 { times.append(Self.milliseconds(ContinuousClock.now - start)) }
        }
        let median = times.sorted()[times.count / 2]
        print("X6 preview frame: median \(String(format: "%.1f", median)) ms over 60 frames (bar 15 ms)")
        if Self.asserting { #expect(median <= 15, "median \(median) ms") }
    }

    /// The source length of the export bar: the full 60 s when the bar is asserted (the Mac batch,
    /// `BUGEYE_REQUIRE_ENCODER=1`), a 5 s smoke run of the same path otherwise, since a hosted runner asserts nothing
    /// and the full run cost ~42 s of every macos job (CI-speed request, 5 Dec 2026).
    static func exportBarSeconds(asserting: Bool) -> Double { asserting ? 60 : 5 }

    @Test func theExportBarRunsInFullOnlyWhereItIsAsserted() {
        #expect(Self.exportBarSeconds(asserting: true) == 60)
        #expect(Self.exportBarSeconds(asserting: false) == 5)
    }

    /// A 60 s 2560 × 1440 H.264 recording with zoom and burned captions exports in ≤ 60 s (asserted in the Mac
    /// batch); on hosted CI the same path runs on a 5 s source and only its output is checked.
    @Test(.enabled(EncoderProbe.noH264) { await EncoderProbe.shouldRun(.h264) })
    func a2560x1440ExportWithZoomAndCaptions() async throws {
        let duration = Self.exportBarSeconds(asserting: Self.asserting)
        let dir = try TempDirectory()
        defer { dir.remove() }
        let writing = ContinuousClock.now
        let source = try await SyntheticMovie.write(
            to: dir.file("source.mov"), width: 2560, height: 1440, duration: duration, tone: true)
        let label = "\(Int(duration)) s of 2560 × 1440 H.264"
        print(
            "X6 export: the \(label) source took \(Int(Self.milliseconds(ContinuousClock.now - writing))) ms to write")
        let work = try ExportFixtures.workFolder(in: dir)
        let start = ContinuousClock.now
        do {
            let output = try await MediaExporter().export(
                ExportFixtures.job(
                    source: source, edit: ExportFixtures.edit(width: 2560, height: 1440, duration: duration),
                    format: .mp4(captions: .burnedIn), work: work, composer: { CaptionBandComposer(outputSize: $0) }),
                progress: { _ in })
            let seconds = Self.milliseconds(ContinuousClock.now - start) / 1000
            let bar = Self.asserting ? "bar 60 s" : "smoke run, bar asserted in the Mac batch"
            print("X6 export: \(String(format: "%.1f", seconds)) s for \(label) (\(bar))")
            // The file itself, not the exporter's echo of the job (claude-review on #55).
            let format = try await ExportFixtures.videoFormat(output.file)
            #expect(format.size == CGSize(width: 2560, height: 1440))
            let written = try await AVURLAsset(url: output.file).load(.duration).seconds
            #expect(abs(written - duration) <= 1.0 / 30 + 0.001, "written \(written) s")
            if Self.asserting { #expect(seconds <= 60, "\(seconds) s") }
        } catch ExportError.timedOut where !Self.asserting {
            print("X6 export: timed out after the deadline (\(label))")
        }
    }
}
