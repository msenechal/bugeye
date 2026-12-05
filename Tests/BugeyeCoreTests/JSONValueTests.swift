import BugeyeCore
import Foundation
import Testing

@Suite struct JSONValueTests {
    let schema: JSONValue = .object([
        "type": .string("object"),
        "properties": .object([
            "cues": .object(["type": .string("array"), "items": .object(["type": .string("string")])]),
            "count": .object(["type": .string("integer"), "minimum": .integer(0)]),
        ]),
        "required": .array([.string("cues"), .string("count")]),
        "additionalProperties": .bool(false),
    ])

    /// Keys come out sorted with `.sortedKeys`, as `AnthropicWire` encodes (JSONEncoder keeps no keyed-container
    /// order on Linux, so the encoder's option is what makes a body stable).
    @Test func encodesObjectKeysSortedWithSortedKeys() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        let json = String(decoding: try encoder.encode(schema), as: UTF8.self)
        #expect(
            json
                == #"{"additionalProperties":false,"properties":{"count":{"minimum":0,"type":"integer"},"cues":{"items":{"type":"string"},"type":"array"}},"required":["cues","count"],"type":"object"}"#
        )
    }

    @Test func encodesEveryKind() throws {
        let value: JSONValue = .array([.string("a"), .number(1.5), .integer(-2), .bool(true), .null])
        #expect(String(decoding: try JSONEncoder().encode(value), as: UTF8.self) == #"["a",1.5,-2,true,null]"#)
    }

    @Test func roundTripsThroughCodable() throws {
        let value: JSONValue = .object([
            "s": schema, "n": .number(0.25), "z": .null, "b": .bool(false), "i": .integer(7),
        ])
        #expect(try JSONDecoder().decode(JSONValue.self, from: JSONEncoder().encode(value)) == value)
    }

    @Test func decodesIntegersAndNumbersApart() throws {
        let decoded = try JSONDecoder().decode(JSONValue.self, from: Data(#"[1, 1.5, true, null, "x"]"#.utf8))
        #expect(decoded == .array([.integer(1), .number(1.5), .bool(true), .null, .string("x")]))
    }

    @Test func anLLMRequestHasNoSchemaByDefault() {
        let request = LLMRequest(model: "claude-opus-5-5", messages: [.user("hi")], maxTokens: 16)
        #expect(request.outputSchema == nil)
        let structured = LLMRequest(
            model: "claude-opus-5-5", messages: [.user("hi")], maxTokens: 16, effort: .low, outputSchema: schema)
        #expect(structured.outputSchema == schema)
    }
}
