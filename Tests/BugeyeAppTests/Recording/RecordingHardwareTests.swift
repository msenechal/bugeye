import AVFoundation
import BugeyeCore
import BugeyeTestSupport
import CoreGraphics
import Foundation
import RecordingCore
import Synchronization
import Testing

@testable import BugeyeApp

/// What this Mac can do, probed once per test run (user ruling, 29 Nov 2026): hosted runners can't grant Screen
/// Recording, the microphone or the camera, and have no camera. A test whose probe fails is reported as not run,
/// with the reason, never as passed; the Mac batch runs them all on the user's Mac (spec §9 items 2 and 4).
enum HardwareProbe {
    /// Screen Recording granted (checked without prompting) and a display to record.
    static let screen: Bool = CGPreflightScreenCaptureAccess() && CGMainDisplayID() != 0

    static let microphone: Bool =
        AVCaptureDevice.authorizationStatus(for: .audio) == .authorized && AVCaptureDevice.default(for: .audio) != nil

    static let camera: Bool =
        AVCaptureDevice.authorizationStatus(for: .video) == .authorized && AVCaptureDevice.default(for: .video) != nil

    static let noScreen =
        "Not run: this Mac hasn't granted Screen Recording (hosted runners can't). Runs in the Mac batch."
    static let noMicrophone =
        "Not run: no microphone, or microphone access not granted (hosted runners have neither). Runs in the Mac batch."
    static let noCamera =
        "Not run: no camera, or camera access not granted (hosted runners have neither). Runs in the Mac batch."
}

@Suite struct RecordingHardwareTests {
    /// Records `seconds` of the main display's top-left 200 × 200 pt through the real stream, counted from the
    /// take's first frame. The take starts at the stream's first frame after `beginTake`, and a loaded runner
    /// delivers it late: a fixed sleep after `beginTake` measured that latency, not the recording (main fbfebc9,
    /// no frame in 1 s, then 0.48 s of 1.5 s). Nil, with an issue, when no movie was made.
    private func record(_ options: RecordingOptions, seconds: Double, in dir: TempDirectory) async throws -> URL? {
        let url = dir.file("Take-\(UUID().uuidString.lowercased()).mov")
        let started = Flag()
        var callbacks = StreamRecorder.Callbacks()
        callbacks.firstFrame = { _, _ in started.set() }
        let recorder = StreamRecorder(callbacks: callbacks)
        try await recorder.prepare(
            StreamRequest(
                display: CGMainDisplayID(), sourceRect: CGRect(x: 0, y: 0, width: 200, height: 200),
                options: options, window: nil, overlayWindowIDs: [], output: url))
        recorder.beginTake()
        await waitUntil(within: .seconds(30)) { started.isSet }
        guard started.isSet else {
            Issue.record("the stream delivered no frame in 30 s")
            await recorder.cancel()
            return nil
        }
        try await Task.sleep(for: .seconds(seconds))
        guard case .movie(let movie, let duration) = try await recorder.stop() else {
            Issue.record("no frames were recorded")
            return nil
        }
        #expect(duration > seconds / 2)
        return movie
    }

    /// Spec §9 item 2's experiment: a 1 s `SCStream` recording, tagged BT.709.
    @Test(.enabled(if: HardwareProbe.screen, Comment(rawValue: HardwareProbe.noScreen)))
    func aOneSecondStreamRecording() async throws {
        let dir = try TempDirectory()
        defer { dir.remove() }
        let movie = try #require(try await record(RecordingOptions(), seconds: 1, in: dir))
        let asset = AVURLAsset(url: movie)
        let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
        let format = try #require(try await track.load(.formatDescriptions).first)
        let primaries = CMFormatDescriptionGetExtension(
            format, extensionKey: kCMFormatDescriptionExtension_ColorPrimaries)
        #expect((primaries as? String) == (kCMFormatDescriptionColorPrimaries_ITU_R_709_2 as String))
        let size = try await track.load(.naturalSize)
        #expect(size.width >= 200)
    }

    /// The microphone reaches the movie as its own audio track.
    @Test(.enabled(if: HardwareProbe.screen && HardwareProbe.microphone, Comment(rawValue: HardwareProbe.noMicrophone)))
    func theMicrophoneIsRecorded() async throws {
        let dir = try TempDirectory()
        defer { dir.remove() }
        let movie = try #require(try await record(RecordingOptions(mic: true), seconds: 1.5, in: dir))
        let tracks = try await AVURLAsset(url: movie).loadTracks(withMediaType: .audio)
        #expect(tracks.count == 1)
    }

    /// The default camera delivers frames (what the bubble shows).
    @Test(.enabled(if: HardwareProbe.camera, Comment(rawValue: HardwareProbe.noCamera)))
    func theCameraDeliversFrames() async throws {
        let device = try #require(AVCaptureDevice.default(for: .video))
        let session = AVCaptureSession()
        session.addInput(try AVCaptureDeviceInput(device: device))
        let output = AVCaptureVideoDataOutput()
        let counter = FrameCounter()
        output.setSampleBufferDelegate(counter, queue: DispatchQueue(label: "camera-test"))
        session.addOutput(output)
        session.startRunning()
        defer { session.stopRunning() }
        let end = ContinuousClock.now + .seconds(30)
        while counter.frames == 0, ContinuousClock.now < end { try await Task.sleep(for: .milliseconds(50)) }
        #expect(counter.frames > 0)
    }
}

/// Set once, read from any thread.
final class Flag: Sendable {
    private let value = Mutex(false)
    var isSet: Bool { value.withLock { $0 } }
    func set() { value.withLock { $0 = true } }
}

final class FrameCounter: NSObject, AVCaptureVideoDataOutputSampleBufferDelegate, Sendable {
    private let count = Mutex(0)
    var frames: Int { count.withLock { $0 } }

    func captureOutput(
        _ output: AVCaptureOutput, didOutput sampleBuffer: CMSampleBuffer, from connection: AVCaptureConnection
    ) {
        count.withLock { $0 += 1 }
    }
}
