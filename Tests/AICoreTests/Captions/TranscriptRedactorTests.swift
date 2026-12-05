import AICore
import Foundation
import Testing

/// `design/07` §2.5's must-flag and must-not-flag tables (captions S16). Runs on Linux and in the `macos` job.
@Suite struct TranscriptRedactorTests {
    static let flagTable: [(String, String)] = [
        ("my key is sk-ant-api03-AbCdEfGhIjKlMnOpQrStUvWx", "sk-ant-api03-AbCdEfGhIjKlMnOpQrStUvWx"),
        ("sk-proj-abcdefghijklmnop1234", "sk-proj-abcdefghijklmnop1234"),
        ("token ghp_1234567890abcdefghij", "ghp_1234567890abcdefghij"),
        ("github_pat_11ABCDEFG0123456789abc", "github_pat_11ABCDEFG0123456789abc"),
        ("xoxb-1234567890-abcdefghij", "xoxb-1234567890-abcdefghij"),
        ("glpat-abcdefghij1234567890", "glpat-abcdefghij1234567890"),
        ("AIzaSyA1234567890abcdefgh", "AIzaSyA1234567890abcdefgh"),
        ("SG.abcdefghijklmnopqrst.uvwxyz123", "SG.abcdefghijklmnopqrst.uvwxyz123"),
        ("aws AKIAIOSFODNN7EXAMPLE here", "AKIAIOSFODNN7EXAMPLE"),
        ("eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.abc123_-x", "eyJhbGciOiJIUzI1NiJ9.eyJzdWIiOiIxIn0.abc123_-x"),
        ("password: hunter2", "hunter2"),
        ("NEO4J_PASSWORD=s3cretpw", "s3cretpw"),
        ("api_key = 'abcdef123'", "abcdef123"),
        ("neo4j+s://neo4j:hunter22@db.example.io", "neo4j:hunter22"),
        ("redis://:pw1234@host", ":pw1234"),
        ("Authorization: Bearer abc.DEF-123_xyz", "abc.DEF-123_xyz"),
        ("card 4111 1111 1111 1111 please", "4111 1111 1111 1111"),
        ("5555-5555-5555-4444", "5555-5555-5555-4444"),
        ("mail morgan@example.com now", "morgan@example.com"),
        ("call (415) 555-0132", "(415) 555-0132"),
        ("call 415-555-0132", "415-555-0132"),
        ("+44 20 7946 0958", "+44 20 7946 0958"),
        ("server 10.0.12.7 is down", "10.0.12.7"),
        ("blob c2VjcmV0X2tleV9mb3JfdGVzdGluZ19vbmx5Ng==", "c2VjcmV0X2tleV9mb3JfdGVzdGluZ19vbmx5Ng=="),
        ("Zx9Qp2Lm7Tr4Vb8Nc1Hd6Kf3Jw5Ys0Ga", "Zx9Qp2Lm7Tr4Vb8Nc1Hd6Kf3Jw5Ys0Ga"),
        ("password abc 3f7868a2b9c04d1e8f2a6b5c7d9e0f13", "3f7868a2b9c04d1e8f2a6b5c7d9e0f13"),
    ]

    static let quietTable: [String] = [
        "Open the settings and click save",
        "password: abc",
        "bolt://localhost:7687",
        "api-gateway-deployment-7d9f8b6c5d-x2k4j",
        "Q3_Revenue_Forecast_FINAL_v2_reviewed",
        #""integrity": "sha512-Xr4bV9nQ2LmT7pZ0kW3yH8sJ1cF6gD5aE+QwErTyUiOp==""#,
        "sourceMappingURL=data:application/json;base64,eyJ2ZXJzaW9uIjozLCJmaWxlIjoiYXBwLmpzIn0x",
        "Change-Id: I3f7868a2b9c04d1e8f2a6b5c7d9e0f13a4b5c6d7",
        "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGh7Qw9Zx3Lp",
        "request_id=3f2504e0-4f89-11d3-9a0c-0305e82c3301",
        "traceId=4bf92f3577b34da6a3ce929d0e0e4736 spanId=00f067aa0ba902b7",
        #""tokenType": "bearer", "id": "3f2504e0-4f89-11d3-9a0c-0305e82c3301""#,
        "NEO4J_AUTH_ENABLED_FOR_CLUSTER_2=true",
        "at 1729674842003 ms",
        "127.0.0.1 and 0.0.0.0",
        "version 2.4.1 on port 7687",
        "on 2026-12-05 at 10:30",
        "999.1.1.1",
        "1234 5678 9012 3456",
    ]

    @Test(arguments: flagTable.indices) func mustFlag(_ index: Int) {
        let (text, flagged) = Self.flagTable[index]
        // Every character of the secret is inside some flagged range: a rule flagging only part of it fails.
        let ns = text as NSString
        let secret = ns.range(of: flagged)
        let ranges = TranscriptRedactor.ranges(in: text)
        let covered = (secret.location..<(secret.location + secret.length)).allSatisfy { offset in
            ranges.contains { $0.location <= offset && offset < $0.location + $0.length }
        }
        #expect(covered, "\(text) → \(ranges.map { ns.substring(with: $0) })")
    }

    @Test(arguments: quietTable) func mustNotFlag(_ text: String) {
        let found = TranscriptRedactor.ranges(in: text).map { (text as NSString).substring(with: $0) }
        #expect(found.isEmpty, "\(text) → \(found)")
    }

    @Test func aCardNumberSpokenAcrossWordsIsFlaggedInEveryWord() {
        let words = ["my", "card", "is", "4111", "1111", "1111", "1111,", "thanks"]
        #expect(TranscriptRedactor.flaggedWords(words) == [3, 4, 5, 6])
    }

    @Test func aPasswordSpokenAcrossWordsFlagsItsValue() {
        let words = ["the", "password:", "hunter2", "okay"]
        #expect(TranscriptRedactor.flaggedWords(words) == [2])
        #expect(TranscriptRedactor.redactWords(words) == ["the", "password:", "[redacted]", "okay"])
    }

    @Test func aKeyInOneWordRedactsOnlyThatWord() {
        #expect(
            TranscriptRedactor.redact("my key is sk-ant-api03-AbCdEfGhIjKlMnOpQrStUvWx okay")
                == "my key is [redacted] okay")
    }

    @Test func aPrivateKeyBlockIsFlaggedToItsEnd() {
        let words = "here -----BEGIN RSA PRIVATE KEY----- MIIEow abc -----END RSA PRIVATE KEY----- done"
            .components(separatedBy: " ")
        #expect(TranscriptRedactor.flaggedWords(words) == Set(1...10))
    }

    @Test func plainTermsAreNotFlagged() {
        #expect(!TranscriptRedactor.flags("Neo4j"))
        #expect(TranscriptRedactor.flags("morgan@example.com"))
    }
}
