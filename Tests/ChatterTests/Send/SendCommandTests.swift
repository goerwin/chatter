import AppKit
import XCTest
@testable import Chatter

@MainActor
final class SendCommandTests: XCTestCase {
    func testReadsTheMessageAndOptionsLikeAShellCommand() throws {
        let request = try SendCommand.parse(
            ["--chat", " Fix Grammar ", "--instructions", "Fix it.", "--replace", "I has a question."], standardInput: { "" }
        )
        XCTAssertEqual(request, ChatRequest(message: "I has a question.", chat: "Fix Grammar", instructions: "Fix it.", replace: true))
        XCTAssertEqual(try SendCommand.parse(["-"], standardInput: { "From a pipe\n" }).message, "From a pipe\n")
        XCTAssertEqual(try SendCommand.parse(["--", "--not an option"], standardInput: { "" }).message, "--not an option")

        for (arguments, problem) in [
            ([], "The message is empty."),
            (["  "], "The message is empty."),
            (["--replace", "Hi"], "--replace needs --chat."),
            (["--chat"], "--chat needs a value."),
            (["--color", "red", "Hi"], "Unknown option --color."),
            (["Hi", "there"], "Pass the message as one argument (quote it)."),
        ] {
            XCTAssertThrowsError(try SendCommand.parse(arguments, standardInput: { "" })) { error in
                XCTAssertEqual(error as? SendCommand.Failure, .usage(problem), "\(arguments)")
            }
        }
    }

    func testMessagesStartTheNamedChatAndReplaceStartsItOver() async throws {
        let provider = ScriptedProvider()
        var instructionsSent: [String?] = []
        let model = ChatsModel(storage: InMemoryChatStorage(), lastSelection: ModelSelection()) { _, instructions in
            instructionsSent.append(instructions)
            return provider
        }
        defer { RequestInbox.onRequest = nil }

        // A message that arrives while Chatter is still starting waits for it.
        let first = try requestFile(ChatRequest(message: "I has a question.", chat: "Fix Grammar", instructions: "Fix grammar."))
        RequestInbox.open([first])
        XCTAssertFalse(FileManager.default.fileExists(atPath: first.path), "The file is removed once read")
        RequestInbox.onRequest = model.receive
        await waitUntil { provider.requests.count == 1 }
        XCTAssertEqual(model.selectedChat?.title, "Fix Grammar")
        XCTAssertEqual(model.selectedChat?.instructions, "Fix grammar.")
        XCTAssertEqual(instructionsSent.last, "Fix grammar.")
        provider.finish("I have a question.")
        await waitUntil { !model.isGenerating }

        // Without --replace, the message continues the same chat.
        RequestInbox.open([try requestFile(ChatRequest(message: "More formal", chat: "Fix Grammar"))])
        await waitUntil { provider.requests.count == 2 }
        XCTAssertEqual(provider.requests[1].map(\.content), ["I has a question.", "I have a question.", "More formal"])
        provider.finish("I would like to ask a question.")
        await waitUntil { !model.isGenerating }

        // --replace starts it over with the new instructions, and the sidebar keeps one chat.
        RequestInbox.open([try requestFile(ChatRequest(message: "She dont care.", chat: "Fix Grammar", instructions: "Fix it.", replace: true))])
        await waitUntil { provider.requests.count == 3 }
        XCTAssertEqual(provider.requests[2].map(\.content), ["She dont care."])
        XCTAssertEqual(instructionsSent.last, "Fix it.")
        XCTAssertEqual(model.chats.map(\.title), ["Fix Grammar"])
    }

    func testEveryModelGetsTheChatsInstructionsLast() {
        XCTAssertEqual(
            ChatInstructions.compose(custom: "Be brief.", chat: " Fix grammar. "),
            ChatInstructions.builtIn + "\n\nBe brief.\n\nFix grammar."
        )
        XCTAssertEqual(ChatInstructions.compose(custom: nil, chat: "Fix grammar."), ChatInstructions.builtIn + "\n\nFix grammar.")
    }

    private func requestFile(_ request: ChatRequest) throws -> URL {
        let url = FileManager.default.temporaryDirectory.appending(path: "\(UUID()).\(RequestInbox.fileExtension)")
        try JSONEncoder().encode(request).write(to: url)
        return url
    }
}

@MainActor
final class SendCommandModelTests: XCTestCase {
    private let models = [
        ModelEntry(source: .claudeCode, id: "haiku", name: "Haiku"),
        ModelEntry(source: .claudeCode, id: "opus", name: "Opus"),
        ModelEntry(source: .account(Account(id: "work", name: "Work", kind: .anthropic)), id: "opus", name: "Opus API"),
        ModelEntry(source: .appleIntelligence, id: "default", name: "Apple Intelligence"),
    ]

    func testModelAndEffortArePickedFromYourModels() throws {
        func parse(_ arguments: [String]) throws -> ChatRequest {
            try SendCommand.parse(arguments + ["Hi"], models: models, standardInput: { "" })
        }
        XCTAssertNil(try parse([]).model, "Without them, Settings' defaults apply")
        XCTAssertEqual(try parse(["--model", "HAIKU", "--effort", "low"]).model, ModelSelection(key: "claudeCode:haiku", effort: .low))
        XCTAssertEqual(try parse(["--model", "Opus API"]).model, ModelSelection(key: "work:opus"))
        XCTAssertEqual(try parse(["--model", "claudeCode:opus"]).model, ModelSelection(key: "claudeCode:opus"))
        XCTAssertEqual(try parse(["--effort", "max"]).model, ModelSelection(effort: .max))

        var warnings: [String] = []
        let missing = try SendCommand.parse(["--model", "gpt", "--effort", "high", "Hi"], models: models, warn: { warnings.append($0) }, standardInput: { "" })
        XCTAssertEqual(missing.model, ModelSelection(effort: .high), "A model that isn't on this Mac falls back to the default")
        XCTAssertEqual(warnings, ["\"gpt\" isn't available on this Mac, so Chatter uses the default model. Models: claudeCode:haiku, claudeCode:opus, work:opus, appleIntelligence:default."])

        for (arguments, problem) in [
            (["--model", "opus"], "\"opus\" matches several models. Use one of: claudeCode:opus, work:opus."),
            (["--effort", "huge"], "--effort must be one of low, medium, high, xhigh, max."),
            (["--model", "default", "--effort", "low"], "Apple Intelligence doesn't take an effort level."),
        ] {
            XCTAssertThrowsError(try parse(arguments)) { error in
                XCTAssertEqual(error as? SendCommand.Failure, .usage(problem))
            }
        }
    }

    func testChatsFromOtherAppsUseTheirModelOrSettingsDefault() async throws {
        let provider = ScriptedProvider()
        var used: [ModelSelection] = []
        var defaultSelection: ModelSelection? = ModelSelection(key: "claudeCode:haiku", effort: .low)
        let model = ChatsModel(
            storage: InMemoryChatStorage(), lastSelection: ModelSelection(key: "claudeCode:opus"),
            defaultSelection: { defaultSelection }
        ) { selection, _ in
            used.append(selection)
            return provider
        }

        model.receive(ChatRequest(message: "One", chat: "Fix Grammar"))
        await waitUntil { provider.requests.count == 1 }
        XCTAssertEqual(used.last, ModelSelection(key: "claudeCode:haiku", effort: .low), "Settings' default")
        provider.finish("Done")
        await waitUntil { !model.isGenerating }

        model.receive(ChatRequest(message: "Two", chat: "Fix Grammar", replace: true, model: ModelSelection(key: "claudeCode:opus", effort: .max)))
        await waitUntil { provider.requests.count == 2 }
        XCTAssertEqual(used.last, ModelSelection(key: "claudeCode:opus", effort: .max), "--model wins")
        provider.finish("Done")
        await waitUntil { !model.isGenerating }

        defaultSelection = nil
        model.receive(ChatRequest(message: "Three", chat: "Translate"))
        await waitUntil { provider.requests.count == 3 }
        XCTAssertEqual(used.last, ModelSelection(key: "claudeCode:opus"), "No default: the one you used last")
        provider.finish("Done")
        await waitUntil { !model.isGenerating }

        model.receive(ChatRequest(message: "Four", chat: "Summarize", model: ModelSelection(effort: .high)))
        await waitUntil { provider.requests.count == 4 }
        XCTAssertEqual(used.last, ModelSelection(key: "claudeCode:opus", effort: .high), "Only an effort: the fallback model at that effort")
    }
}
