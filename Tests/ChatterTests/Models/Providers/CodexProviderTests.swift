import Foundation
import XCTest
@testable import Chatter

@MainActor
final class CodexProviderTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    /// A stand-in for `codex app-server` that records what it gets and answers each request with
    /// `respond`, a shell `case` on the line, where `$id` is the request's ID. `afterThreadStart`
    /// runs before it reads the message.
    private func codex(account: String = #"{"type":"chatgpt"}"#, afterThreadStart: String = "", respond: String) throws -> URL {
        let executable = directory.appending(path: "codex")
        try """
        #!/bin/sh
        dir="$(dirname "$0")"
        printf '%s\\n' "$@" > "$dir/args.txt"
        while IFS= read -r line; do
          printf '%s\\n' "$line" >> "$dir/requests.txt"
          id=$(echo "$line" | sed -n 's/.*"id":\\([0-9]*\\).*/\\1/p')
          case "$line" in
            *'"method":"initialized"'*) ;;
            *'"method":"initialize"'*) echo "{\\"id\\":$id,\\"result\\":{}}" ;;
            *'"method":"account/read"'*) echo "{\\"id\\":$id,\\"result\\":{\\"account\\":\(account.replacingOccurrences(of: "\"", with: "\\\""))}}" ;;
            *'"method":"config/read"'*) echo "{\\"id\\":$id,\\"result\\":{\\"config\\":{\\"mcp_servers\\":{\\"computer-use\\":{}}}}}" ;;
            *'"method":"thread/start"'*) echo "{\\"id\\":$id,\\"result\\":{\\"thread\\":{\\"id\\":\\"t1\\"}}}"; \(afterThreadStart.isEmpty ? ":" : afterThreadStart) ;;
        \(respond)
          esac
        done
        """.write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        return executable
    }

    private func requests() throws -> [[String: Any]] {
        try String(contentsOf: directory.appending(path: "requests.txt"), encoding: .utf8)
            .split(whereSeparator: \.isNewline)
            .compactMap { try JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
    }

    private func params(of method: String) throws -> [String: Any] {
        try XCTUnwrap(requests().first { $0["method"] as? String == method }?["params"] as? [String: Any])
    }

    private func reply(_ provider: CodexProvider, to messages: [ChatMessage]) async throws -> [String] {
        var updates: [String] = []
        try await provider.generate(messages: messages) { updates.append($0) }
        return updates
    }

    func testStreamsTheReplyInAReadOnlyThreadWithoutYourMCPServers() async throws {
        let executable = try codex(respond: #"""
            *'"method":"turn/start"'*)
              echo "{\"id\":$id,\"result\":{\"turn\":{\"id\":\"u1\"}}}"
              echo '{"method":"item/agentMessage/delta","params":{"itemId":"m1","delta":"Hi"}}'
              echo '{"method":"item/agentMessage/delta","params":{"itemId":"m1","delta":" Ana"}}'
              echo '{"method":"turn/completed","params":{"turn":{"status":"completed"}}}' ;;
        """#)
        let provider = CodexProvider(model: "gpt-5.6-luna", effort: .high, instructions: "Keep answers short.", executableURL: executable)

        let updates = try await reply(provider, to: [
            ChatMessage(role: .user, content: "My name is Ana"),
            ChatMessage(role: .assistant, content: "Nice to meet you"),
            ChatMessage(role: .user, content: "What's my name?"),
        ])

        XCTAssertEqual(updates, ["Hi", "Hi Ana"])
        let thread = try params(of: "thread/start")
        XCTAssertEqual(thread["model"] as? String, "gpt-5.6-luna")
        XCTAssertEqual(thread["ephemeral"] as? Bool, true)
        XCTAssertEqual(thread["sandbox"] as? String, "read-only")
        XCTAssertEqual(thread["config"] as? [String: Bool], ["mcp_servers.computer-use.enabled": false])
        XCTAssertTrue((thread["baseInstructions"] as? String)?.contains("Keep answers short.") == true, "Your instructions replace Codex's own")
        let turn = try params(of: "turn/start")
        XCTAssertEqual(turn["effort"] as? String, "high")
        let text = try XCTUnwrap((turn["input"] as? [[String: Any]])?.first?["text"] as? String)
        XCTAssertTrue(text.contains("<user>\nMy name is Ana\n</user>"))
        XCTAssertTrue(text.hasSuffix("What's my name?"))
        let arguments = try String(contentsOf: directory.appending(path: "args.txt"), encoding: .utf8)
        XCTAssertTrue(arguments.contains("features.computer_use=false"))
    }

    func testASignedOutCodexExplainsHowToSignIn() async throws {
        let provider = CodexProvider(model: "gpt-5.6-luna", executableURL: try codex(account: "null", respond: ""))
        do {
            _ = try await reply(provider, to: [ChatMessage(role: .user, content: "Hi")])
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error.localizedDescription, CodexProvider.signInMessage)
        }
    }

    func testAFailedTurnShowsCodexsReason() async throws {
        let executable = try codex(respond: #"""
            *'"method":"turn/start"'*)
              echo "{\"id\":$id,\"result\":{}}"
              echo '{"method":"error","params":{"error":{"message":"Reconnecting"},"willRetry":true}}'
              echo '{"method":"turn/completed","params":{"turn":{"status":"failed","error":{"message":"You have hit your usage limit."}}}}' ;;
        """#)
        do {
            _ = try await reply(CodexProvider(model: "gpt-5.6-luna", executableURL: executable), to: [ChatMessage(role: .user, content: "Hi")])
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error.localizedDescription, "Codex couldn't answer: You have hit your usage limit.")
        }
    }

    func testQuittingBeforeReadingALongMessageShowsItsError() async throws {
        let executable = try codex(afterThreadStart: "echo nope >&2; exit 1", respond: "")
        do {
            _ = try await reply(CodexProvider(model: "gpt-5.6-luna", executableURL: executable), to: [longMessage])
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error.localizedDescription, "Codex stopped: nope")
        }
    }

    func testASlowCodexDoesNotFreezeTheApp() async throws {
        let executable = try codex(afterThreadStart: "sleep 1", respond: #"""
            *'"method":"turn/start"'*)
              echo "{\"id\":$id,\"result\":{}}"
              echo '{"method":"item/agentMessage/delta","params":{"itemId":"m1","delta":"Hi"}}'
              echo '{"method":"turn/completed","params":{"turn":{"status":"completed"}}}' ;;
        """#)
        let provider = CodexProvider(model: "gpt-5.6-luna", executableURL: executable)
        var updates: [String] = []
        let freeze = try await longestFreeze { updates = try await reply(provider, to: [longMessage]) }
        XCTAssertLessThan(freeze, .milliseconds(500))
        XCTAssertEqual(updates, ["Hi"])
    }

    func testStoppingEndsCodex() async throws {
        let executable = try codex(respond: #"""
            *'"method":"turn/start"'*)
              echo "{\"id\":$id,\"result\":{}}"
              echo '{"method":"item/agentMessage/delta","params":{"itemId":"m1","delta":"Hi"}}'
              sleep 5 ;;
        """#)
        let provider = CodexProvider(model: "gpt-5.6-luna", executableURL: executable)
        let task = Task { try await provider.generate(messages: [ChatMessage(role: .user, content: "Hi")]) { _ in } }
        try await Task.sleep(for: .milliseconds(500))
        let started = Date()
        task.cancel()
        _ = await task.result
        XCTAssertLessThan(Date().timeIntervalSince(started), 2)
    }

    func testListsTheModelsYourLoginCanUse() async throws {
        let executable = try codex(respond: #"""
            *'"method":"model/list"'*)
              echo "{\"id\":$id,\"result\":{\"data\":[{\"id\":\"gpt-5.6-luna\",\"displayName\":\"GPT-5.6-Luna\"}],\"nextCursor\":null}}" ;;
        """#)
        let models = try await ModelCatalog.codexModels(executableURL: executable)
        XCTAssertEqual(models, [ModelCatalog.Item(id: "gpt-5.6-luna", name: "GPT-5.6-Luna")])
    }

    func testInstalledCodexRemembersEarlierTurns() async throws {
        guard ProcessInfo.processInfo.environment["CHATTER_TEST_CODEX"] == "1" else {
            throw XCTSkip("Set CHATTER_TEST_CODEX=1 to test the installed Codex (uses your ChatGPT account).")
        }
        let models = try await ModelCatalog.codexModels()
        let model = try XCTUnwrap(models.first)
        let updates = try await reply(CodexProvider(model: model.id, effort: .low), to: [
            ChatMessage(role: .user, content: "Remember my code: apricot-71. Reply only Noted."),
            ChatMessage(role: .assistant, content: "Noted."),
            ChatMessage(role: .user, content: "What is my code? Reply with only the code."),
        ])
        XCTAssertTrue(updates.last?.contains("apricot-71") == true, updates.last ?? "")
    }
}
