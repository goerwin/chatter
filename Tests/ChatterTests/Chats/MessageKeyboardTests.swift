import AppKit
import XCTest
@testable import Chatter

@MainActor
final class MessageKeyboardTests: XCTestCase {
    func testPagingScrollsThroughALongMessageThenMovesTheFocus() {
        let frames = [CGRect(x: 0, y: 0, width: 600, height: 100), CGRect(x: 0, y: 110, width: 600, height: 900), CGRect(x: 0, y: 1020, width: 600, height: 100)]
        let screen = CGRect(x: 0, y: 0, width: 600, height: 400)
        // The focused message continues below the screen: page through it.
        XCTAssertEqual(MessagePaging.step(down: true, focused: 1, frames: frames, visible: screen), .scroll(toY: 352))
        // Its end is in view: the next message that isn't fully in view gets the focus.
        let lower = CGRect(x: 0, y: 700, width: 600, height: 400)
        XCTAssertEqual(MessagePaging.step(down: true, focused: 1, frames: frames, visible: lower), .focus(2, atTop: true))
        XCTAssertEqual(MessagePaging.step(down: false, focused: 1, frames: frames, visible: lower), .scroll(toY: 348))
        XCTAssertEqual(MessagePaging.step(down: false, focused: 1, frames: frames, visible: CGRect(x: 0, y: 110, width: 600, height: 400)), .focus(0, atTop: false))
        XCTAssertNil(MessagePaging.step(down: false, focused: 0, frames: frames, visible: screen))
    }

    func testCodeBlocksAreFoundWithoutTheirFences() {
        XCTAssertEqual(MessageCopy.codeBlocks(in: "Run:\n\n```sh\nmake test\nmake build\n```\n\nand `inline`\n\n```\necho done\n```"),
                       ["make test\nmake build", "echo done"])
    }

    func testTabStepsThroughAMessagesActionsAndReturnRunsThem() async throws {
        var chat = Chat()
        chat.messages = [
            ChatMessage(role: .user, content: "First question"),
            ChatMessage(role: .assistant, content: "First **answer**"),
            ChatMessage(role: .user, content: "Show me"),
            ChatMessage(role: .assistant, content: "Run:\n\n```sh\nmake test\n```"),
        ]
        let model = ChatsModel(storage: InMemoryChatStorage([chat]), provider: ScriptedProvider())
        model.selectedChatID = chat.id
        let pasteboard = NSPasteboard(name: .init("chatter-tests-\(UUID())"))
        let window = await makeWindow(model: model, pasteboard: pasteboard)
        defer { window.close() }
        let monitor = FocusCycle.installTabKeys()
        defer { NSEvent.removeMonitor(monitor) }
        let messages = try XCTUnwrap(window.contentView?.firstDescendant { $0.identifier == MessageKeyboard.identifier })
        window.makeFirstResponder(messages)
        await settle(window)

        // Home goes to the first message; Down to the second.
        await pressKey("", code: 115, in: window)
        await pressKey("c", code: 8, in: window)
        XCTAssertEqual(pasteboard.string(forType: .string), "First question")
        await pressKey("", code: 125, in: window)

        // Tab: Copy, then Copy Markdown, each run with Return.
        await pressKey("\t", code: 48, in: window)
        await pressKey("\r", code: 36, in: window)
        XCTAssertEqual(pasteboard.string(forType: .string), "First answer")
        await pressKey("\t", code: 48, in: window)
        await pressKey("\r", code: 36, in: window)
        XCTAssertEqual(pasteboard.string(forType: .string), "First **answer**")

        // End, then Tab past Copy and Copy Markdown to the code block's button.
        await pressKey("", code: 119, in: window)
        for _ in 1...3 { await pressKey("\t", code: 48, in: window) }
        await pressKey(" ", code: 49, in: window)
        XCTAssertEqual(pasteboard.string(forType: .string), "make test")
        let codeButton = try XCTUnwrap(descendants(of: CodeCopyButton.self, in: window.contentView!).first)
        XCTAssertFalse(codeButton.isHidden, "The focused code button shows")
        XCTAssertEqual(codeButton.accessibilityLabel(), "Copied", "Space presses the button itself, checkmark included")
        let label = try XCTUnwrap(descendants(of: ButtonLabel.self, in: window.contentView!).first { !$0.isHidden })
        XCTAssertEqual(label.text, "Copied")

        // Past the last action, Tab leaves for the chat list; Shift+Tab comes back.
        await pressKey("\t", code: 48, in: window)
        XCTAssertTrue(window.firstResponder is NSTableView)
        await pressKey("\u{19}", code: 48, modifiers: .shift, in: window)
        XCTAssertTrue(window.firstResponder === messages)
    }
}
