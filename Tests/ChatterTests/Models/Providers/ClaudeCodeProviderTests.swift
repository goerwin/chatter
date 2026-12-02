import Foundation
import XCTest
@testable import Chatter

@MainActor
final class ClaudeCodeProviderTests: XCTestCase {
    private var directory: URL!

    override func setUp() async throws {
        directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: directory)
    }

    /// A stand-in for `claude` that records its input and arguments.
    private func provider(_ script: String) throws -> ClaudeCodeProvider {
        let executable = directory.appending(path: "claude")
        try "#!/bin/sh\ndir=\"$(dirname \"$0\")\"\ncat > \"$dir/stdin.txt\"\nprintf '%s\\n' \"$@\" > \"$dir/args.txt\"\n\(script)\n"
            .write(to: executable, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: executable.path)
        return ClaudeCodeProvider(model: "opus", instructions: "Keep answers short.", executableURL: executable)
    }

    func testStreamsTheReplyWithTheChatOnStandardInput() async throws {
        let provider = try provider(#"""
        echo '{"type":"system","subtype":"init"}'
        echo '{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hi"}}}'
        echo '{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":" there"}}}'
        echo '{"type":"result","subtype":"success","is_error":false,"result":"Hi there"}'
        """#)
        var updates: [String] = []
        try await provider.generate(messages: [
            ChatMessage(role: .user, content: "My name is Ana"),
            ChatMessage(role: .assistant, content: "Nice to meet you"),
            ChatMessage(role: .user, content: "What's my name?"),
        ]) { updates.append($0) }

        XCTAssertEqual(updates, ["Hi", "Hi there"])
        let input = try String(contentsOf: directory.appending(path: "stdin.txt"), encoding: .utf8)
        XCTAssertTrue(input.contains("<user>\nMy name is Ana\n</user>"))
        XCTAssertTrue(input.contains("<assistant>\nNice to meet you\n</assistant>"))
        XCTAssertTrue(input.hasSuffix("What's my name?"))
        let arguments = try String(contentsOf: directory.appending(path: "args.txt"), encoding: .utf8)
        XCTAssertTrue(arguments.contains("--no-session-persistence\n"))
        XCTAssertTrue(arguments.contains("--model\nopus\n"))
        XCTAssertTrue(arguments.contains("--tools\nWebSearch,WebFetch\n"), "Claude can search the web")
        XCTAssertTrue(arguments.contains("--allowedTools\nWebSearch,WebFetch\n"), "Without asking, since nobody can answer")
        XCTAssertTrue(arguments.contains("Keep answers short."), "Your instructions go in the system prompt")
    }

    func testASignedOutClaudeCodeExplainsHowToSignIn() async throws {
        let provider = try provider(#"""
        echo '{"type":"result","subtype":"success","is_error":true,"result":"Not logged in · Please run /login"}'
        exit 1
        """#)
        do {
            try await provider.generate(messages: [ChatMessage(role: .user, content: "Hi")]) { _ in }
            XCTFail("Expected an error")
        } catch {
            XCTAssertEqual(error.localizedDescription, "Sign in to Claude Code first: run claude in Terminal, then /login.")
        }
    }

    func testStoppingEndsTheProcess() async throws {
        let provider = try provider(#"""
        echo '{"type":"stream_event","event":{"type":"content_block_delta","index":0,"delta":{"type":"text_delta","text":"Hi"}}}'
        sleep 5
        """#)
        let task = Task { try await provider.generate(messages: [ChatMessage(role: .user, content: "Hi")]) { _ in } }
        try await Task.sleep(for: .milliseconds(300))
        let started = Date()
        task.cancel()
        _ = await task.result
        XCTAssertLessThan(Date().timeIntervalSince(started), 2)
    }

    func testInstalledClaudeCodeRemembersEarlierTurns() async throws {
        guard ProcessInfo.processInfo.environment["CHATTER_TEST_CLAUDE_CODE"] == "1" else {
            throw XCTSkip("Set CHATTER_TEST_CLAUDE_CODE=1 to test the installed Claude Code (uses your Claude account).")
        }
        var reply = ""
        try await ClaudeCodeProvider(model: "haiku").generate(messages: [
            ChatMessage(role: .user, content: "Remember my code: apricot-71. Reply only Noted."),
            ChatMessage(role: .assistant, content: "Noted."),
            ChatMessage(role: .user, content: "What is my code? Reply with only the code."),
        ]) { reply = $0 }
        XCTAssertTrue(reply.contains("apricot-71"), reply)
    }
}
