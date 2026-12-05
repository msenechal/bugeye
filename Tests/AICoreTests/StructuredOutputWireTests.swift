import AICore
import BugeyeCore
import BugeyeTestSupport
import Foundation
import Testing

/// A2: `output_config` carries `effort` and `format` (structured outputs), and is left out when both are nil.
@Suite struct StructuredOutputWireTests {
    let schema: JSONValue = .object([
        "type": .string("object"),
        "properties": .object(["text": .object(["type": .string("string")])]),
        "required": .array([.string("text")]),
        "additionalProperties": .bool(false),
    ])

    func body(effort: LLMEffort?, schema: JSONValue?) throws -> String {
        let request = LLMRequest(
            model: "claude-haiku-5-5", messages: [.user("hi")], maxTokens: 64, effort: effort, outputSchema: schema)
        return String(decoding: try AnthropicWire.httpRequest(for: request, apiKey: "k").body, as: UTF8.self)
    }

    @Test func effortOnly() throws {
        #expect(
            try body(effort: .low, schema: nil)
                == #"{"max_tokens":64,"messages":[{"content":[{"text":"hi","type":"text"}],"role":"user"}],"model":"claude-haiku-5-5","output_config":{"effort":"low"}}"#
        )
    }

    @Test func schemaOnly() throws {
        #expect(
            try body(effort: nil, schema: schema)
                == #"{"max_tokens":64,"messages":[{"content":[{"text":"hi","type":"text"}],"role":"user"}],"model":"claude-haiku-5-5","output_config":{"format":{"schema":{"additionalProperties":false,"properties":{"text":{"type":"string"}},"required":["text"],"type":"object"},"type":"json_schema"}}}"#
        )
    }

    @Test func effortAndSchema() throws {
        #expect(
            try body(effort: .medium, schema: schema)
                == #"{"max_tokens":64,"messages":[{"content":[{"text":"hi","type":"text"}],"role":"user"}],"model":"claude-haiku-5-5","output_config":{"effort":"medium","format":{"schema":{"additionalProperties":false,"properties":{"text":{"type":"string"}},"required":["text"],"type":"object"},"type":"json_schema"}}}"#
        )
    }

    @Test func neither() throws {
        #expect(
            try body(effort: nil, schema: nil)
                == #"{"max_tokens":64,"messages":[{"content":[{"text":"hi","type":"text"}],"role":"user"}],"model":"claude-haiku-5-5"}"#
        )
    }

    @Test func fakeLLMRecordsTheSchema() async throws {
        let fake = FakeLLM([.success(FakeLLM.reply("{}"))])
        _ = try await fake.send(LLMRequest(model: "m", messages: [.user("x")], maxTokens: 8, outputSchema: schema))
        #expect(fake.requests.map(\.outputSchema) == [schema])
    }
}
