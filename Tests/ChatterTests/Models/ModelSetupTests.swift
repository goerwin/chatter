import AppKit
import Foundation
import XCTest
@testable import Chatter

@MainActor
final class ModelSetupTests: XCTestCase {
    private var session: URLSession!
    private let local = Account(id: "local", name: "Local", kind: .openaiCompatible)

    override func setUp() {
        super.setUp()
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [StubURLProtocol.self]
        session = URLSession(configuration: configuration)
        StubURLProtocol.status = 200
    }

    func testTheModelsSettingKeepsOrderAndExplainsMistakes() throws {
        let config = try Config.parse(Data(#"""
        {
          "models": [
            { "source": "claudeCode", "id": "opus", "name": "Opus", "effort": "high" },
            { "source": "local", "id": "qwen3:8b" },
            { "source": "gocode", "id": "claude-opus-5-5", "effort": "max" }
          ],
          "accounts": [
            { "id": "local", "name": "Local", "type": "openaiCompatible" },
            { "id": "gocode", "name": "GoCode", "type": "anthropic", "keyHeader": "bearer" }
          ],
          "defaultModel": "gocode:claude-opus-5-5"
        }
        """#.utf8))
        XCTAssertEqual(config.models.map(\.key), ["claudeCode:opus", "local:qwen3:8b", "gocode:claude-opus-5-5"])
        XCTAssertEqual(config.models[0].effort, .high)
        XCTAssertEqual(config.models[1].name, "qwen3:8b")
        XCTAssertEqual(config.accounts[1].keyHeader, .bearer)
        XCTAssertEqual(config.models[2].source.title, "GoCode")

        for (json, expected) in [
            (#"{ "models": [{ "source": "openai", "id": "x" }] }"#, "must be one of"),
            (#"{ "models": [{ "source": "claudeCode" }] }"#, #""models[0].id""#),
            (#"{ "accounts": [{ "id": "l", "name": "L", "type": "openaiCompatible" }], "models": [{ "source": "l", "id": "x", "effort": "high" }] }"#, "doesn't apply to L models"),
            (#"{ "models": [{ "source": "claudeCode", "id": "opus" }, { "source": "claudeCode", "id": "opus" }] }"#, "listed twice"),
            (#"{ "accounts": [{ "id": "Work", "name": "W", "type": "anthropic" }] }"#, "lower case letters"),
            (#"{ "accounts": [{ "id": "w", "name": "W", "type": "anthropic" }, { "id": "w", "name": "X", "type": "openai" }] }"#, "Two accounts"),
            (#"{ "accounts": [{ "id": "w", "name": "W", "type": "gemini" }] }"#, #""accounts[0].type" must be one of"#),
            (#"{ "accounts": [{ "id": "w", "name": "W", "type": "openai", "baseURL": "https://x.com" }] }"#, #"unknown field "baseURL""#),
            (#"{ "accounts": [{ "id": "w", "name": "W", "type": "openai", "keyHeader": "bearer" }] }"#, "only applies to Anthropic"),
            (#"{ "accounts": [{ "id": "w", "name": "W", "type": "openai", "apiKey": "sk" }] }"#, #"unknown field "apiKey""#),
            (#"{ "defaultModel": "work:opus" }"#, #""defaultModel" must be a source"#),
            (#"{ "localServerURL": "http://localhost:11434" }"#, "Unknown setting"),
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
        let secrets = InMemorySecretStore()
        try await OpenAICompatibleProvider(account: local, model: "qwen3:8b", secrets: secrets, session: session)
            .generate(messages: [ChatMessage(role: .user, content: "Hi")]) { updates.append($0) }
        XCTAssertEqual(updates, ["Hel", "Hello"])
        XCTAssertEqual(StubURLProtocol.lastRequest?.url?.absoluteString, "http://localhost:11434/v1/chat/completions")
        XCTAssertNil(StubURLProtocol.lastRequest?.value(forHTTPHeaderField: "authorization"), "Local servers take no key")
        XCTAssertEqual(StubURLProtocol.lastBody?["model"] as? String, "qwen3:8b")

        let gateway = Account(id: "gateway", name: "Gateway", kind: .openaiCompatible, baseURL: URL(string: "https://gateway.example.com"))
        secrets.values[gateway.secretName] = "sk-gateway"
        try await OpenAICompatibleProvider(account: gateway, model: "gpt-5.5", secrets: secrets, session: session)
            .generate(messages: [ChatMessage(role: .user, content: "Hi")]) { _ in }
        XCTAssertEqual(StubURLProtocol.lastRequest?.url?.absoluteString, "https://gateway.example.com/v1/chat/completions")
        XCTAssertEqual(StubURLProtocol.lastRequest?.value(forHTTPHeaderField: "authorization"), "Bearer sk-gateway")
    }

    func testModelListsComeFromTheAccount() async throws {
        StubURLProtocol.body = #"{"data":[{"id":"claude-opus-5-5","display_name":"Claude Opus 5.5"},{"id":"claude-haiku-5-5","display_name":"Claude Haiku 5.5"}]}"#
        let gateway = Account(id: "gocode", name: "GoCode", kind: .anthropic, baseURL: URL(string: "https://gateway.example.com"), keyHeader: .bearer)
        let anthropic = try await ModelCatalog.models(for: gateway, key: "sk-gateway", session: session)
        XCTAssertEqual(anthropic, [.init(id: "claude-opus-5-5", name: "Claude Opus 5.5"), .init(id: "claude-haiku-5-5", name: "Claude Haiku 5.5")])
        XCTAssertEqual(StubURLProtocol.lastRequest?.url?.absoluteString, "https://gateway.example.com/v1/models?limit=100")
        XCTAssertEqual(StubURLProtocol.lastRequest?.value(forHTTPHeaderField: "authorization"), "Bearer sk-gateway")

        StubURLProtocol.body = #"{"data":[{"id":"gpt-5.5"},{"id":"text-embedding-3-large"},{"id":"gpt-4o-mini-tts"},{"id":"gpt-5.5-mini"}]}"#
        let openAI = try await ModelCatalog.models(for: Account(id: "openai", name: "OpenAI", kind: .openai), key: "sk-test", session: session)
        XCTAssertEqual(openAI.map(\.id), ["gpt-5.5", "gpt-5.5-mini"], "Only models that chat")
        XCTAssertEqual(StubURLProtocol.lastRequest?.url?.absoluteString, "https://api.openai.com/v1/models")

        StubURLProtocol.body = #"{"data":[{"id":"qwen3:8b"},{"id":"llama3.2:3b"}]}"#
        let models = try await ModelCatalog.models(for: local, key: nil, session: session)
        XCTAssertEqual(models.map(\.id), ["llama3.2:3b", "qwen3:8b"])

        StubURLProtocol.status = 401
        StubURLProtocol.body = #"{"error":{"message":"bad key"}}"#
        do {
            _ = try await ModelCatalog.models(for: Account(id: "openai", name: "OpenAI", kind: .openai), key: "sk-bad", session: session)
            XCTFail("A rejected key must explain itself")
        } catch {
            XCTAssertEqual(error.localizedDescription, "OpenAI didn't accept the API key. Check it in Settings › Models.")
        }
    }

    func testWithoutModelsThePickerOffersToAddOne() async throws {
        let model = ChatsModel(storage: InMemoryChatStorage(), provider: ScriptedProvider())
        let window = await makeWindow(model: model)
        defer { window.close() }
        let picker = try XCTUnwrap(window.contentView?.firstDescendant { $0.identifier == ModelPicker.identifier } as? NSPopUpButton)
        XCTAssertEqual(picker.menu?.items.first?.title, "Add a Model…")
        XCTAssertNil(window.contentView?.firstDescendant { $0.identifier == EffortPicker.identifier })
    }

    func testThePickerNamesTheSourceOfTheChosenModel() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID())/config.json")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"""
        { "accounts": [{ "id": "gocode", "name": "GoCode", "type": "anthropic" }],
          "models": [{ "source": "gocode", "id": "claude-opus-5-5", "name": "Claude Opus 5.5" }, { "source": "appleIntelligence", "id": "default", "name": "Apple Intelligence" }] }
        """#.utf8).write(to: file)
        let settings = SettingsStore(fileURL: file, machine: MachineSettings(defaults: UserDefaults(suiteName: "chatter-tests-\(UUID())")!))
        let chats = ChatsModel(storage: InMemoryChatStorage(), lastSelection: ModelSelection(key: "gocode:claude-opus-5-5")) { _, _ in ScriptedProvider() }
        let window = await makeWindow(model: chats, settings: settings)
        defer { window.close() }
        let picker = try XCTUnwrap(window.contentView?.firstDescendant { $0.identifier == ModelPicker.identifier } as? NSPopUpButton)
        XCTAssertEqual(picker.menu?.items.first?.title, "GoCode · Claude Opus 5.5")

        chats.selection = ModelSelection(key: "appleIntelligence:default")
        await settle(window)
        XCTAssertEqual(picker.menu?.items.first?.title, "Apple Intelligence", "Not named twice")
    }

    func testTheEffortMenuIsRebuiltOnlyWhenTheEffortChanges() async throws {
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID())/config.json")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"{ "models": [{ "source": "claudeCode", "id": "opus", "name": "Opus" }] }"#.utf8).write(to: file)
        let settings = SettingsStore(fileURL: file, machine: MachineSettings(defaults: UserDefaults(suiteName: "chatter-tests-\(UUID())")!))
        let provider = ScriptedProvider()
        let chats = ChatsModel(storage: InMemoryChatStorage(), lastSelection: ModelSelection(key: "claudeCode:opus")) { _, _ in provider }
        let window = await makeWindow(model: chats, settings: settings)
        defer { window.close() }
        chats.draft = "Hi"
        chats.send()
        await waitUntil { provider.requests.count == 1 }
        await settle(window)
        let picker = try XCTUnwrap(window.contentView?.firstDescendant { $0.identifier == EffortPicker.identifier } as? NSPopUpButton)
        let item = try XCTUnwrap(picker.menu?.items.last)

        provider.update("Hello")
        await settle(window)
        XCTAssertTrue(picker.menu?.items.last === item, "A reply's text doesn't touch the menu")

        chats.selection.effort = .low
        await settle(window)
        XCTAssertEqual(picker.menu?.items.first?.title, Effort.low.title)
        XCTAssertEqual(picker.menu?.items.filter { $0.state == .on }.map(\.title), [Effort.low.title])
    }

    func testEveryModelGetsChattersInstructionsThenYours() async throws {
        let instructions = ChatInstructions.compose(custom: "  Keep answers short.  ")
        XCTAssertTrue(instructions.hasPrefix(ChatInstructions.builtIn))
        XCTAssertTrue(instructions.hasSuffix("\n\nKeep answers short."))
        XCTAssertEqual(ChatInstructions.compose(custom: " "), ChatInstructions.builtIn)

        StubURLProtocol.body = "data: {\"type\":\"content_block_delta\",\"index\":0,\"delta\":{\"type\":\"text_delta\",\"text\":\"Hi\"}}\n\n"
        let secrets = InMemorySecretStore()
        let anthropic = Account(id: "anthropic", name: "Anthropic", kind: .anthropic)
        secrets.values[anthropic.secretName] = "sk-ant-test"
        try await AnthropicAPIProvider(account: anthropic, model: "claude-opus-5-5", instructions: instructions, secrets: secrets, session: session)
            .generate(messages: [ChatMessage(role: .user, content: "Hi")]) { _ in }
        XCTAssertEqual(StubURLProtocol.lastBody?["system"] as? String, instructions)

        StubURLProtocol.body = "data: {\"choices\":[{\"delta\":{\"content\":\"Hi\"}}]}\n\ndata: [DONE]\n\n"
        try await OpenAICompatibleProvider(account: local, model: "qwen3:8b", instructions: instructions, secrets: secrets, session: session)
            .generate(messages: [ChatMessage(role: .user, content: "Hi")]) { _ in }
        let sent = StubURLProtocol.lastBody?["messages"] as? [[String: String]]
        XCTAssertEqual(sent?.first, ["role": "system", "content": instructions])
        XCTAssertEqual(sent?.last, ["role": "user", "content": "Hi"])
    }
}
