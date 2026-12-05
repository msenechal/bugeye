import Foundation

/// The environment variables that force hardware- and model-gated tests to run, and fail, whatever their probe says
/// (Wave 2 contracts N17, N24, plan P7). The probes themselves live in each epic's test folder; every Mac batch sets
/// the variables for the tests it runs. A gated test reports `Not run: …` with its reason when this says no.
public enum ProbeOverride: String, CaseIterable, Sendable {
    /// `SpeechProbe` (captions).
    case speech
    /// `OnDeviceModelProbe` (captions).
    case appleIntelligence
    /// `EncoderProbe` (export).
    case encoder

    public var variable: String {
        switch self {
        case .speech: "BUGEYE_REQUIRE_SPEECH"
        case .appleIntelligence: "BUGEYE_REQUIRE_APPLE_INTELLIGENCE"
        case .encoder: "BUGEYE_REQUIRE_ENCODER"
        }
    }

    /// True when the variable is exactly "1".
    public func isForced(in environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        environment[variable] == "1"
    }

    /// True when forced (the probe isn't asked), else the probe's answer.
    public func shouldRun(
        in environment: [String: String] = ProcessInfo.processInfo.environment, probe: () async -> Bool
    ) async -> Bool {
        if isForced(in: environment) { return true }
        return await probe()
    }
}
