import Foundation
import XCTest
@testable import Chatter

/// Answers requests with a canned response, standing in for api.anthropic.com.
final class StubURLProtocol: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var status = 200
    nonisolated(unsafe) static var body = ""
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
        client?.urlProtocol(self, didLoad: Data(Self.body.utf8))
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
