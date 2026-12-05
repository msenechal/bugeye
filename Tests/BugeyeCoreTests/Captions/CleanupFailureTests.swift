import BugeyeCore
import Testing

@Suite struct CleanupFailureTests {
    @Test func logNamesAreCaseNamesOnly() {
        let cases: [(CleanupFailure, String)] = [
            (.missingKey, "missingKey"), (.llm(.missingKey), "missingKey"),
            (.llm(.http(status: 529, type: "overloaded_error", message: "secret text", code: nil)), "http 529"),
            (.llm(.transport("secret text")), "transport"), (.llm(.decoding("sk-ant-secret")), "decoding"),
            (.llm(.refused(category: "cyber")), "refused"), (.llm(.truncated), "truncated"), (.unusable, "unusable"),
            (.tooLong, "tooLong"), (.busy, "busy"), (.failed, "failed"), (.cancelled, "cancelled"),
        ]
        for (failure, name) in cases { #expect(failure.logName == name) }
    }

    @Test func aChunksLastWordIsGlobal() {
        let chunk = CleanupChunk(firstWord: 10, words: ["a", "b", "c"], draft: [], vocabulary: [])
        #expect(chunk.lastWord == 12)
    }
}
