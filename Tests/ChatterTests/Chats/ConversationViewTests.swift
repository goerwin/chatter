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

    func testAStreamingReplyNeverGetsShorterWhileUnfinishedMarkdownComesIn() async throws {
        let provider = ScriptedProvider()
        let model = ChatsModel(storage: InMemoryChatStorage(), provider: provider)
        let window = await makeWindow(model: model)
        defer { window.close() }
        try await type("Hi", andSendIn: window)
        await waitUntil { provider.requests.count == 1 }

        // A lone "1." or an opening code fence renders shorter than the text before it.
        let markdown = "Intro text for the reply.\n\n## Heading\n\n1. First item\n2. Second item\n\n```swift\nlet value = 42\n```\n\nThe end."
        var heights: [CGFloat] = []
        for end in 1...markdown.count {
            provider.update(String(markdown.prefix(end)))
            await settle(window, seconds: 0.02)
            let reply = descendants(of: NSTextView.self, in: window.contentView!).first { $0.string.hasPrefix("Intro") }
            if let reply { heights.append(reply.frame.height) }
        }
        XCTAssertEqual(heights, heights.sorted(), "The reply must not lose lines and get them back while it streams")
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

    func testOpeningALongChatShowsItsLastMessage() async throws {
        var long = Chat()
        for index in 1...8 {
            long.messages.append(ChatMessage(role: .user, content: "Question \(index)"))
            long.messages.append(ChatMessage(role: .assistant, content: (1...12).map { "Line \($0) of answer \(index), long enough to wrap across the column." }.joined(separator: "\n\n")))
        }
        let model = ChatsModel(storage: InMemoryChatStorage([long, Chat()]), provider: ScriptedProvider())
        let window = await makeWindow(model: model)
        defer { window.close() }

        model.selectedChatID = long.id
        await settle(window, seconds: 0.6)
        let scroll = try XCTUnwrap(descendants(of: NSScrollView.self, in: window.contentView!)
            .max { ($0.documentView?.frame.height ?? 0) < ($1.documentView?.frame.height ?? 0) })
        let document = try XCTUnwrap(scroll.documentView)
        XCTAssertGreaterThan(document.frame.height, scroll.contentView.bounds.height * 2)
        // The bottom inset is the space kept clear under the composer.
        XCTAssertGreaterThanOrEqual(scroll.contentView.bounds.maxY, document.frame.height - 4, "The last message must be in view")
    }

    func testAFewLinesInTheComposerSettleInsteadOfRedrawingForever() async throws {
        let model = ChatsModel(storage: InMemoryChatStorage(), provider: ScriptedProvider())
        let window = await makeWindow(model: model)
        defer { window.close() }
        let scroll = try XCTUnwrap(composer(in: window).enclosingScrollView)
        model.draft = "First line of text\nSecond line of text\nThird line of text"
        await settle(window, seconds: 0.3)

        var samples: [Bool] = []
        for _ in 1...15 {
            await settle(window, seconds: 0.02)
            samples.append(scroll.hasVerticalScroller)
        }
        XCTAssertEqual(Set(samples), [false], "The scroll bar must stay off for three lines, not flip on and off")
    }
}
