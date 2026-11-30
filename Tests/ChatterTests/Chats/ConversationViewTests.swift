import AppKit
import XCTest
@testable import Chatter

@MainActor
final class ConversationViewTests: XCTestCase {
    func testStreamingLongRepliesIntoAnExistingChatRendersMarkdown() async throws {
        let provider = ScriptedProvider()
        let model = ChatsModel(storage: InMemoryChatStorage(), provider: provider)
        let window = await makeWindow(model: model)
        defer { window.close() }

        try await type("Hi", andSendIn: window)
        await waitUntil { provider.requests.count == 1 }
        await settle(window)
        provider.finish("Hello!")
        await waitUntil { !model.isGenerating }
        await settle(window)

        try await type("Write a detailed 40 line markdown guide about tea, with headings, numbered lists, a table and a code block", andSendIn: window)
        await waitUntil { provider.requests.count == 2 }
        await settle(window)
        var reply = ""
        for line in 1...40 {
            reply += line.isMultiple(of: 10) ? "## Section **\(line)**\n\n" : "\(line). Item with some longer text that wraps across the line\n"
            provider.update(reply)
            if line == 20 { window.setContentSize(NSSize(width: 700, height: 500)) }
            await settle(window, seconds: 0.03)
        }
        provider.finish(reply)
        await waitUntil { !model.isGenerating }
        await settle(window)

        let texts = descendants(of: NSTextView.self, in: window.contentView!).map(\.string)
        XCTAssertTrue(texts.contains { $0.contains("Section 40") && !$0.contains("**") }, "\(texts)")
    }

    func testReturnQueuesWhileReplyingAndSendNowInterrupts() async throws {
        let provider = ScriptedProvider()
        let model = ChatsModel(storage: InMemoryChatStorage(), provider: provider)
        let window = await makeWindow(model: model)
        defer { window.close() }

        try await type("First question", andSendIn: window)
        await waitUntil { provider.requests.count == 1 }
        provider.update("Partial answer")
        try await type("Second question", andSendIn: window)
        XCTAssertEqual(model.queuedMessages.map(\.content), ["Second question"])
        XCTAssertEqual(provider.requests.count, 1)
        XCTAssertEqual(try composer(in: window).string, "")

        let input = try composer(in: window)
        input.insertText("Actually, answer this", replacementRange: input.selectedRange())
        model.send(interrupting: true)
        await waitUntil { provider.requests.count == 2 }
        XCTAssertEqual(provider.requests[1].map(\.content), [
            "First question", "Partial answer", "Second question\n\nActually, answer this",
        ])
        XCTAssertTrue(model.queuedMessages.isEmpty)
    }

    func testTheComposerShowsAScrollBarOnlyWhenItsTextOverflows() async throws {
        let model = ChatsModel(storage: InMemoryChatStorage(), provider: ScriptedProvider())
        let window = await makeWindow(model: model)
        defer { window.close() }
        let scroll = try XCTUnwrap(composer(in: window).enclosingScrollView)
        XCTAssertFalse(scroll.hasVerticalScroller)

        model.draft = (1...30).map { "Line \($0)" }.joined(separator: "\n")
        await settle(window)
        XCTAssertTrue(scroll.hasVerticalScroller)

        model.draft = ""
        await settle(window)
        XCTAssertFalse(scroll.hasVerticalScroller)
    }
}
