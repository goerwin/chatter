import Foundation
import XCTest
@testable import Chatter

/// Answers requests with a canned response, standing in for api.anthropic.com.
final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var status = 200
    nonisolated(unsafe) static var body = ""
    /// Bodies for the next requests, in order; `body` once they run out.
    nonisolated(unsafe) static var queuedBodies: [String] = []
    nonisolated(unsafe) static var lastRequest: URLRequest?
    nonisolated(unsafe) static var lastBody: [String: Any]?

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }

    override func startLoading() {
        Self.lastRequest = request
        if let stream = request.httpBodyStream {
            stream.open()
            var data = Data()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable {
                let count = stream.read(&buffer, maxLength: buffer.count)
                if count <= 0 { break }
                data.append(buffer, count: count)
            }
            stream.close()
            Self.lastBody = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        }
        let response = HTTPURLResponse(url: request.url!, statusCode: Self.status, httpVersion: nil, headerFields: nil)!
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        let body = Self.queuedBodies.isEmpty ? Self.body : Self.queuedBodies.removeFirst()
        client?.urlProtocol(self, didLoad: Data(body.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }

    override func stopLoading() {}
}

@MainActor
final class InMemorySecretStore: SecretStore {
    var values: [String: String] = [:]
    func secret(_ name: String) -> String? { values[name] }
    func setSecret(_ value: String?, for name: String) throws { values[name] = value }
}

@MainActor
final class AnthropicAPIProviderTests: XCTestCase {
    private var session: URLSession!
    private let secrets = InMemorySecretStore()
    private let account = Account(id: "anthropic", name: "Anthropic", kind: .anthropic)

    override func setUp() {
        super.setUp()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        session = URLSession(configuration: configuration)
        StubURLProtocol.status = 200
        StubURLProtocol.queuedBodies = []
        secrets.values[account.secretName] = "sk-ant-test"
    }

    private func events(_ events: [String]) -> String {
        events.map { "event: x\ndata: \($0)\n\n" }.joined()
    }

    func testStreamsTheReplyAndSendsTheWholeChat() async throws {
        StubURLProtocol.body = events([
            #"{"type":"message_start","message":{"model":"claude-opus-5-5"}}"#,
            #"{"type":"content_block_start","index":0,"content_block":{"type":"thinking","thinking":""}}"#,
            #"{"type":"content_block_start","index":1,"content_block":{"type":"text","text":""}}"#,
            #"{"type":"content_block_delta","index":1,"delta":{"type":"text_delta","text":"Hello"}}"#,
            #"{"type":"content_block_delta","index":1,"delta":{"type":"text_delta","text":" there"}}"#,
            #"{"type":"message_delta","delta":{"stop_reason":"end_turn"}}"#,
        ])
        var updates: [String] = []
        try await AnthropicAPIProvider(account: account, model: "claude-opus-5-5", secrets: secrets, session: session).generate(messages: [
            ChatMessage(role: .user, content: "Hi"), ChatMessage(role: .assistant, content: "Hey"), ChatMessage(role: .user, content: "Again"),
        ]) { updates.append($0) }

        XCTAssertEqual(updates, ["Hello", "Hello there"])
        let request = try XCTUnwrap(StubURLProtocol.lastRequest)
        XCTAssertEqual(request.url?.absoluteString, "https://api.anthropic.com/v1/messages")
        XCTAssertNil(request.value(forHTTPHeaderField: "authorization"))
        XCTAssertEqual(request.value(forHTTPHeaderField: "x-api-key"), "sk-ant-test")
        XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-version"), "2026-10-21")
        XCTAssertEqual(request.value(forHTTPHeaderField: "anthropic-beta"), "server-side-fallback-2026-07-01")
        let body = try XCTUnwrap(StubURLProtocol.lastBody)
        XCTAssertEqual(body["model"] as? String, "claude-opus-5-5")
        XCTAssertEqual(body["fallbacks"] as? String, "default")
        XCTAssertEqual(body["stream"] as? Bool, true)
        XCTAssertEqual((body["messages"] as? [[String: String]])?.map { $0["content"] }, ["Hi", "Hey", "Again"])
    }

    func testClaudeCanSearchTheWeb() async throws {
        StubURLProtocol.body = events([#"{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hi"}}"#])
        for (model, search, fetch) in [
            ("claude-opus-5-5", "web_search_20260209", "web_fetch_20260209"),
            ("claude-sonnet-4-6", "web_search_20260209", "web_fetch_20260209"),
            ("claude-haiku-5-5", "web_search_20250305", "web_fetch_20250910"),
            ("claude-sonnet-4-5", "web_search_20250305", "web_fetch_20250910"),
        ] {
            try await AnthropicAPIProvider(account: account, model: model, secrets: secrets, session: session)
                .generate(messages: [ChatMessage(role: .user, content: "Hi")]) { _ in }
            let tools = try XCTUnwrap(StubURLProtocol.lastBody?["tools"] as? [[String: Any]])
            XCTAssertEqual(tools.map { $0["type"] as? String }, [search, fetch], model)
            XCTAssertEqual(tools.map { $0["name"] as? String }, ["web_search", "web_fetch"])
        }
    }

    func testAPausedSearchResumesAndKeepsTheTextBeforeIt() async throws {
        StubURLProtocol.queuedBodies = [events([
            #"{"type":"message_start","message":{}}"#,
            #"{"type":"content_block_start","index":0,"content_block":{"type":"text","text":""}}"#,
            #"{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Let me check."}}"#,
            #"{"type":"content_block_stop","index":0}"#,
            #"{"type":"content_block_start","index":1,"content_block":{"type":"server_tool_use","id":"srvtoolu_1","name":"web_search","input":{}}}"#,
            #"{"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"{\"query\":"}}"#,
            #"{"type":"content_block_delta","index":1,"delta":{"type":"input_json_delta","partial_json":"\"weather\"}"}}"#,
            #"{"type":"content_block_stop","index":1}"#,
            #"{"type":"message_delta","delta":{"stop_reason":"pause_turn"}}"#,
        ])]
        StubURLProtocol.body = events([
            #"{"type":"message_start","message":{}}"#,
            #"{"type":"content_block_start","index":0,"content_block":{"type":"web_search_tool_result","tool_use_id":"srvtoolu_1","content":[]}}"#,
            #"{"type":"content_block_start","index":1,"content_block":{"type":"text","text":""}}"#,
            #"{"type":"content_block_delta","index":1,"delta":{"type":"text_delta","text":"It's sunny."}}"#,
            #"{"type":"message_delta","delta":{"stop_reason":"end_turn"}}"#,
        ])
        var reply = ""
        try await AnthropicAPIProvider(account: account, model: "claude-opus-5-5", secrets: secrets, session: session)
            .generate(messages: [ChatMessage(role: .user, content: "Weather?")]) { reply = $0 }

        XCTAssertEqual(reply, "Let me check.\n\nIt's sunny.")
        let messages = try XCTUnwrap(StubURLProtocol.lastBody?["messages"] as? [[String: Any]])
        XCTAssertEqual(messages.map { $0["role"] as? String }, ["user", "assistant"])
        let partial = try XCTUnwrap(messages.last?["content"] as? [[String: Any]])
        XCTAssertEqual(partial.first?["text"] as? String, "Let me check.")
        XCTAssertEqual((partial.last?["input"] as? [String: String])?["query"], "weather")
    }

    func testHaikuHasNoServerSideFallback() async throws {
        StubURLProtocol.body = events([#"{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hi"}}"#])
        try await AnthropicAPIProvider(account: account, model: "claude-haiku-5-5", secrets: secrets, session: session)
            .generate(messages: [ChatMessage(role: .user, content: "Hi")]) { _ in }
        XCTAssertNil(StubURLProtocol.lastRequest?.value(forHTTPHeaderField: "anthropic-beta"))
        XCTAssertNil(StubURLProtocol.lastBody?["fallbacks"])
    }

    func testADeclinedReplyClearsItsPartialText() async throws {
        StubURLProtocol.body = events([
            #"{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Partial"}}"#,
            #"{"type":"message_delta","delta":{"stop_reason":"refusal"}}"#,
        ])
        var updates: [String] = []
        do {
            try await AnthropicAPIProvider(account: account, model: "claude-opus-5-5", secrets: secrets, session: session)
                .generate(messages: [ChatMessage(role: .user, content: "Hi")]) { updates.append($0) }
            XCTFail("A refusal must fail the reply")
        } catch ChatGenerationError.refused {
            XCTAssertEqual(updates.last, "")
        }
    }

    func testErrorsSayWhatToDo() async throws {
        StubURLProtocol.status = 401
        StubURLProtocol.body = #"{"type":"error","error":{"type":"authentication_error","message":"invalid x-api-key"}}"#
        await assertFails(containing: "Check it in Settings")

        secrets.values = [:]
        await assertFails(containing: "Add your API key for Anthropic in Settings › Models")
    }

    func testAGatewayGetsItsAddressAndABearerKey() async throws {
        let gateway = Account(id: "gocode", name: "GoCode", kind: .anthropic, baseURL: URL(string: "https://gateway.example.com"), keyHeader: .bearer)
        secrets.values[gateway.secretName] = "sk-gateway"
        StubURLProtocol.body = events([#"{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hi"}}"#])
        try await AnthropicAPIProvider(account: gateway, model: "claude-opus-5-5", secrets: secrets, session: session)
            .generate(messages: [ChatMessage(role: .user, content: "Hi")]) { _ in }
        let request = try XCTUnwrap(StubURLProtocol.lastRequest)
        XCTAssertEqual(request.url?.absoluteString, "https://gateway.example.com/v1/messages")
        XCTAssertEqual(request.value(forHTTPHeaderField: "authorization"), "Bearer sk-gateway")
        XCTAssertNil(request.value(forHTTPHeaderField: "x-api-key"))
    }

    private func assertFails(containing text: String) async {
        do {
            try await AnthropicAPIProvider(account: account, model: "claude-opus-5-5", secrets: secrets, session: session)
                .generate(messages: [ChatMessage(role: .user, content: "Hi")]) { _ in }
            XCTFail("Expected an error")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains(text), error.localizedDescription)
        }
    }
}
