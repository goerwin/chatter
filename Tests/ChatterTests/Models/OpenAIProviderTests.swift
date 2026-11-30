import Foundation
import XCTest
@testable import Chatter

@MainActor
final class OpenAIProviderTests: XCTestCase {
    private var session: URLSession!
    private let secrets = InMemorySecretStore()
    private let account = Account(id: "openai", name: "OpenAI", kind: .openai)

    override func setUp() {
        super.setUp()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        session = URLSession(configuration: configuration)
        StubURLProtocol.status = 200
        secrets.values[account.secretName] = "sk-test"
    }

    private func events(_ events: [String]) -> String {
        events.map { "event: x\ndata: \($0)\n\n" }.joined()
    }

    private func generate(effort: Effort? = nil, instructions: String? = nil, onUpdate: @MainActor (String) -> Void = { _ in }) async throws {
        try await OpenAIProvider(account: account, model: "gpt-5.5", effort: effort, instructions: instructions, secrets: secrets, session: session)
            .generate(messages: [
                ChatMessage(role: .user, content: "Hi"), ChatMessage(role: .assistant, content: "Hey"), ChatMessage(role: .user, content: "Again"),
            ], onUpdate: onUpdate)
    }

    func testStreamsTheReplyThroughTheResponsesAPI() async throws {
        StubURLProtocol.body = events([
            #"{"type":"response.created","response":{"id":"resp_1"}}"#,
            #"{"type":"response.output_text.delta","delta":"Hello"}"#,
            #"{"type":"response.output_text.delta","delta":" there"}"#,
            #"{"type":"response.completed","response":{"id":"resp_1"}}"#,
        ])
        var updates: [String] = []
        try await generate(effort: .high, instructions: "Be brief.") { updates.append($0) }

        XCTAssertEqual(updates, ["Hello", "Hello there"])
        let request = try XCTUnwrap(StubURLProtocol.lastRequest)
        XCTAssertEqual(request.url?.absoluteString, "https://api.openai.com/v1/responses")
        XCTAssertEqual(request.value(forHTTPHeaderField: "authorization"), "Bearer sk-test")
        let body = try XCTUnwrap(StubURLProtocol.lastBody)
        XCTAssertEqual(body["model"] as? String, "gpt-5.5")
        XCTAssertEqual(body["instructions"] as? String, "Be brief.")
        XCTAssertEqual(body["store"] as? Bool, false)
        XCTAssertEqual((body["reasoning"] as? [String: String])?["effort"], "high")
        XCTAssertEqual((body["input"] as? [[String: String]])?.map { $0["role"] }, ["user", "assistant", "user"])
    }

    func testMaxEffortIsOpenAIsHighest() async throws {
        StubURLProtocol.body = events([#"{"type":"response.output_text.delta","delta":"Hi"}"#])
        try await generate(effort: .max)
        XCTAssertEqual((StubURLProtocol.lastBody?["reasoning"] as? [String: String])?["effort"], "xhigh")

        try await generate()
        XCTAssertNil(StubURLProtocol.lastBody?["reasoning"], "No effort: the model's own")
    }

    func testADeclinedReplyClearsItsPartialText() async throws {
        StubURLProtocol.body = events([
            #"{"type":"response.output_text.delta","delta":"Partial"}"#,
            #"{"type":"response.refusal.delta","delta":"I can't help with that."}"#,
        ])
        var updates: [String] = []
        do {
            try await generate { updates.append($0) }
            XCTFail("A refusal must fail the reply")
        } catch ChatGenerationError.refused {
            XCTAssertEqual(updates.last, "")
        }
    }

    func testErrorsSayWhatToDo() async throws {
        StubURLProtocol.status = 401
        StubURLProtocol.body = #"{"error":{"message":"Incorrect API key provided","type":"invalid_request_error"}}"#
        await assertFails(containing: "OpenAI didn't accept the API key")

        StubURLProtocol.status = 200
        StubURLProtocol.body = events([#"{"type":"response.failed","response":{"error":{"code":"server_error","message":"Something broke"}}}"#])
        await assertFails(containing: "OpenAI couldn't answer: Something broke")

        secrets.values = [:]
        await assertFails(containing: "Add your API key for OpenAI in Settings › Models")
    }

    private func assertFails(containing text: String) async {
        do {
            try await generate()
            XCTFail("Expected an error")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains(text), error.localizedDescription)
        }
    }
}
