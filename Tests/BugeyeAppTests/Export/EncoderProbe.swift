import BugeyeTestSupport
import Foundation
import Testing

/// Whether this Mac can encode H.264 and HEVC (export X9, contracts N17): two 64 × 64 frames through
/// `SyntheticMovie`, once per test process per codec. A test that needs a codec the probe says no to reports
/// `Not run: …` with the reason, never passes; `BUGEYE_REQUIRE_ENCODER=1` makes it run, and fail, whatever the probe
/// says (X11, N24). The timeline's Mac batch sets it.
enum EncoderProbe {
    static let noH264: Comment =
        "Not run: this Mac can't encode H.264 here (hosted runners may lack it). Runs in the Mac batch."
    static let noHEVC: Comment =
        "Not run: this Mac can't encode HEVC here (hosted runners may lack it). Runs in the Mac batch."

    static func reason(_ codec: SyntheticMovie.Codec) -> String {
        "Not run: this Mac can't encode \(codec.rawValue) here (hosted runners may lack it). Runs in the Mac batch."
    }

    private static let h264 = Task { await encodes(.h264) }
    private static let hevc = Task { await encodes(.hevc) }

    static func shouldRun(_ codec: SyntheticMovie.Codec) async -> Bool {
        await ProbeOverride.encoder.shouldRun {
            await (codec == .h264 ? h264 : hevc).value
        }
    }

    private static func encodes(_ codec: SyntheticMovie.Codec) async -> Bool {
        guard let dir = try? TempDirectory("encoder-probe") else { return false }
        defer { dir.remove() }
        do {
            try await SyntheticMovie.write(
                to: dir.file("probe.mov"), width: 64, height: 64, duration: 2.0 / 30.0, fps: 30, codec: codec,
                content: .solid(128))
            return true
        } catch {
            return false
        }
    }
}
