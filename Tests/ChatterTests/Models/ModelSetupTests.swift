import AppKit
import Foundation
import XCTest
@testable import Chatter

@MainActor
final class ModelSetupTests: XCTestCase {
    private var session: URLSession!

    override func setUp() {
        super.setUp()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        session = URLSession(configuration: configuration)
        StubURLProtocol.status = 200
    }

    func testTheModelsSettingKeepsOrderAndExplainsMistakes() throws {
        let config = try Config.parse(Data(#"""
        { "models": [
            { "source": "claudeCode", "id": "opus", "name": "Opus", "effort": "high" },
            { "source": "localServer", "id": "qwen3:8b" }
        ] }
        """#.utf8))
        XCTAssertEqual(config.models.map(\.key), ["claudeCode:opus", "localServer:qwen3:8b"])
        XCTAssertEqual(config.models[0].effort, .high)
        XCTAssertEqual(config.models[1].name, "qwen3:8b")

        for (json, expected) in [
            (#"{ "models": [{ "source": "openai", "id": "x" }] }"#, "must be one of"),
            (#"{ "models": [{ "source": "claudeCode" }] }"#, #""models[0].id""#),
            (#"{ "models": [{ "source": "localServer", "id": "x", "effort": "high" }] }"#, "only applies to Claude"),
            (#"{ "models": [{ "source": "claudeCode", "id": "opus" }, { "source": "claudeCode", "id": "opus" }] }"#, "listed twice"),
            (#"{ "localServerURL": "localhost" }"#, "must be a web address"),
        ] {
            XCTAssertThrowsError(try Config.parse(Data(json.utf8)), json) { error in
                XCTAssertTrue((error as? ConfigError)?.message.contains(expected) == true, "\(error)")
            }
        }
    }

    func testEachChatKeepsItsOwnModelAndEffort() async throws {
        let opus = ModelEntry(source: .claudeCode, id: "opus", name: "Opus", effort: .high)
        let apple = ModelEntry(source: .appleIntelligence, id: "default", name: "Apple Intelligence")
        let models = [opus, apple]
        var made: [(String, Effort?)] = []
        let provider = ScriptedProvider()
        let chats = ChatsModel(storage: InMemoryChatStorage(), lastSelection: ModelSelection(key: opus.key)) { selection, _ in
            ModelRouter.provider(for: selection, models: models) { entry, effort, _ in
                made.append((entry.key, effort))
                return provider
            }
        }

        // A first chat on Opus at low effort.
        chats.selection.effort = .low
        chats.draft = "First"
        chats.send()
        await waitUntil { provider.requests.count == 1 }
        XCTAssertEqual(made.last?.0, "claudeCode:opus")
        XCTAssertEqual(made.last?.1, .low)
        let first = try XCTUnwrap(chats.selectedChatID)

        // A second chat switches to Apple Intelligence while the first is still replying.
        chats.newChat()
        XCTAssertEqual(chats.selection, ModelSelection(key: opus.key, effort: .low), "New chats start with the last choice")
        chats.selection = ModelSelection(key: apple.key)
        chats.draft = "Second"
        chats.send()
        provider.finish("First reply")
        await waitUntil { provider.requests.count == 2 }
        XCTAssertEqual(made.last?.0, "appleIntelligence:default")
        XCTAssertNil(made.last?.1, "Apple Intelligence takes no effort")

        // Back in the first chat, its own model and effort are still there.
        chats.selectedChatID = first
        XCTAssertEqual(chats.selection, ModelSelection(key: opus.key, effort: .low))
        provider.finish("Second reply")
        await waitUntil { !chats.isGenerating }
    }

    func testWithNoModelsAReplyExplainsWhereToAddOne() async {
        do {
            try await ModelRouter.provider(for: ModelSelection(), models: []) { _, _, _ in ScriptedProvider() }
                .generate(messages: [ChatMessage(role: .user, content: "Hi")]) { _ in }
            XCTFail("No models must explain where to add one")
        } catch {
            XCTAssertTrue(error.localizedDescription.contains("Settings › Models"))
        }
    }

    func testALocalServerReplyStreams() async throws {
        StubURLProtocol.body = [
            #"{"choices":[{"delta":{"role":"assistant"}}]}"#,
            #"{"choices":[{"delta":{"content":"Hel"}}]}"#,
            #"{"choices":[{"delta":{"content":"lo"}}]}"#,
            "[DONE]",
        ].map { "data: \($0)\n\n" }.joined()
        var updates: [String] = []
        try await LocalServerProvider(baseURL: URL(string: "http://localhost:11434")!, model: "qwen3:8b", session: session)
            .generate(messages: [ChatMessage(role: .user, content: "Hi")]) { updates.append($0) }
        XCTAssertEqual(updates, ["Hel", "Hello"])
        XCTAssertEqual(StubURLProtocol.lastRequest?.url?.absoluteString, "http://localhost:11434/v1/chat/completions")
        XCTAssertEqual(StubURLProtocol.lastBody?["model"] as? String, "qwen3:8b")
    }

    func testModelListsComeFromTheSource() async throws {
        StubURLProtocol.body = #"{"data":[{"id":"claude-opus-5-5","display_name":"Claude Opus 5.5"},{"id":"claude-haiku-5-5","display_name":"Claude Haiku 5.5"}]}"#
        let anthropic = try await ModelCatalog.anthropicModels(key: "sk-ant-test", session: session)
        XCTAssertEqual(anthropic, [.init(id: "claude-opus-5-5", name: "Claude Opus 5.5"), .init(id: "claude-haiku-5-5", name: "Claude Haiku 5.5")])
        XCTAssertEqual(StubURLProtocol.lastRequest?.value(forHTTPHeaderField: "x-api-key"), "sk-ant-test")

        StubURLProtocol.body = #"{"data":[{"id":"qwen3:8b"},{"id":"llama3.2:3b"}]}"#
        let local = try await ModelCatalog.localModels(baseURL: URL(string: "http://localhost:1234")!, session: session)
        XCTAssertEqual(local.map(\.id), ["llama3.2:3b", "qwen3:8b"])
    }

    func testWithoutModelsThePickerOffersToAddOne() async throws {
        let model = ChatsModel(storage: InMemoryChatStorage(), provider: ScriptedProvider())
        let window = await makeWindow(model: model)
        defer { window.close() }
        let picker = try XCTUnwrap(window.contentView?.firstDescendant { $0.identifier == ModelPicker.identifier } as? NSPopUpButton)
        XCTAssertEqual(picker.menu?.items.first?.title, "Add a Model…")
        XCTAssertNil(window.contentView?.firstDescendant { $0.identifier == EffortPicker.identifier })
    }

    func testEveryModelGetsChattersInstructionsThenYours() async throws {
        let instructions = ChatInstructions.compose(custom: "  Keep answers short.  ")
        XCTAssertTrue(instructions.hasPrefix(ChatInstructions.builtIn))
        XCTAssertTrue(instructions.hasSuffix("\n\nKeep answers short."))
        XCTAssertEqual(ChatInstructions.compose(custom: " "), ChatInstructions.builtIn)

        StubURLProtocol.body = "data: {\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"text_delta\",\"text\":\"Hi\"}}\n\n"
        let secrets = InMemorySecretStore()
        secrets.values[AnthropicAPIProvider.apiKeyName] = "sk-ant-test"
        try await AnthropicAPIProvider(model: "claude-opus-5-5", instructions: instructions, secrets: secrets, session: session)
            .generate(messages: [ChatMessage(role: .user, content: "Hi")]) { _ in }
        XCTAssertEqual(StubURLProtocol.lastBody?["system"] as? String, instructions)

        StubURLProtocol.body = "data: {\"choices\":[{\"delta\":{\"content\":\"Hi\"}}]}\n\ndata: [DONE]\n\n"
        try await LocalServerProvider(baseURL: URL(string: "http://localhost:11434")!, model: "qwen3:8b", instructions: instructions, session: session)
            .generate(messages: [ChatMessage(role: .user, content: "Hi")]) { _ in }
        let sent = StubURLProtocol.lastBody?["messages"] as? [[String: String]]
        XCTAssertEqual(sent?.first, ["role": "system", "content": instructions])
        XCTAssertEqual(sent?.last, ["role": "user", "content": "Hi"])
    }
}
