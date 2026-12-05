import BugeyeTestSupport
import Testing

@Suite struct ProbeOverrideTests {
    @Test func theVariablesAreSettled() {
        #expect(ProbeOverride.speech.variable == "BUGEYE_REQUIRE_SPEECH")
        #expect(ProbeOverride.appleIntelligence.variable == "BUGEYE_REQUIRE_APPLE_INTELLIGENCE")
        #expect(ProbeOverride.encoder.variable == "BUGEYE_REQUIRE_ENCODER")
        #expect(ProbeOverride.allCases.count == 3)
    }

    @Test func onlyOneForcesARun() {
        #expect(ProbeOverride.speech.isForced(in: ["BUGEYE_REQUIRE_SPEECH": "1"]))
        #expect(!ProbeOverride.speech.isForced(in: ["BUGEYE_REQUIRE_SPEECH": "0"]))
        #expect(!ProbeOverride.speech.isForced(in: ["BUGEYE_REQUIRE_ENCODER": "1"]))
        #expect(!ProbeOverride.encoder.isForced(in: [:]))
    }

    @Test func theOverrideWinsOverTheProbe() async {
        var probed = 0
        let forced = await ProbeOverride.encoder.shouldRun(in: ["BUGEYE_REQUIRE_ENCODER": "1"]) {
            probed += 1
            return false
        }
        #expect(forced && probed == 0)
        #expect(await ProbeOverride.encoder.shouldRun(in: [:]) { true })
        #expect(!(await ProbeOverride.encoder.shouldRun(in: [:]) { false }))
    }
}
