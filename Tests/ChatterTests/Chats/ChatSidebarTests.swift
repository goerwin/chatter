import AppKit
import XCTest
@testable import Chatter

@MainActor
final class ChatSidebarTests: XCTestCase {
    func testDeleteKeysAskOnlyWhileTheChatListHasFocus() async throws {
        var chat = Chat()
        chat.messages = [ChatMessage(role: .user, content: "Plan the trip")]
        let model = ChatsModel(storage: InMemoryChatStorage([chat]), provider: ScriptedProvider())
        model.selectedChatID = chat.id
        let window = await makeWindow(model: model)
        defer { window.close() }

        // Typing: Backspace edits the message, nothing else.
        let input = try composer(in: window)
        window.makeFirstResponder(input)
        input.insertText("Hi", replacementRange: input.selectedRange())
        await pressKey("\u{7F}", code: 51, in: window)
        XCTAssertNil(window.attachedSheet)
        XCTAssertEqual(input.string, "H")

        // The chat list: Forward Delete (fn+Backspace) and Command+Backspace ask first.
        let list = try XCTUnwrap(window.contentView?.firstDescendant { $0 is NSTableView })
        for (code, modifiers) in [(UInt16(117), NSEvent.ModifierFlags.function), (51, .command)] {
            window.makeFirstResponder(list)
            await settle(window)
            await pressKey(code == 117 ? "\u{F728}" : "\u{7F}", code: code, modifiers: modifiers, in: window)
            let sheet = try XCTUnwrap(window.attachedSheet, "Delete key \(code) must ask first")
            XCTAssertTrue((sheet.contentView?.firstDescendant { ($0 as? NSTextField)?.stringValue.contains("Plan the trip") == true }) != nil)
            window.endSheet(sheet, returnCode: .alertSecondButtonReturn)
            await settle(window)
        }
        XCTAssertEqual(model.chats.count, 1, "Cancel keeps the chat")
    }

    func testTheChatListMovesLikeANativeSidebar() async throws {
        let chats = (1...3).map { index -> Chat in
            var chat = Chat()
            chat.messages = [ChatMessage(role: .user, content: "Chat \(index)")]
            chat.updatedAt = Date(timeIntervalSince1970: Double(10 - index))
            return chat
        }
        let model = ChatsModel(storage: InMemoryChatStorage(chats), provider: ScriptedProvider())
        let window = await makeWindow(model: model)
        defer { window.close() }
        let monitors = [FocusCycle.installTabKeys()]
        defer { monitors.forEach(NSEvent.removeMonitor) }
        let list = try XCTUnwrap(window.contentView?.firstDescendant { $0 is NSTableView })

        // Shift+Tab from the composer lands on the list, which selects the first chat.
        window.makeFirstResponder(try composer(in: window))
        await pressKey("\u{19}", code: 48, modifiers: .shift, in: window)
        await settle(window)
        XCTAssertTrue(window.firstResponder === list)
        XCTAssertEqual(model.selectedChat?.title, "Chat 1")

        // Down moves through every chat, and the focus stays in the list.
        for expected in ["Chat 2", "Chat 3"] {
            await pressKey("\u{F701}", code: 125, in: window)
            await settle(window)
            XCTAssertEqual(model.selectedChat?.title, expected)
            XCTAssertTrue(window.firstResponder === list, "Arrows keep the focus in the list")
        }

        // Return goes to the composer.
        await pressKey("\r", code: 36, in: window)
        await settle(window)
        XCTAssertTrue(window.firstResponder === (try composer(in: window)))
    }

    func testTheChatListCantBeDraggedWiderThanItsMaximum() async throws {
        let window = await makeWindow(model: ChatsModel(storage: InMemoryChatStorage(), provider: ScriptedProvider()))
        defer { window.close() }
        window.setContentSize(NSSize(width: 1400, height: 700))
        await settle(window)
        let split = try XCTUnwrap(descendants(of: NSSplitView.self, in: window.contentView!).first)

        split.setPosition(900, ofDividerAt: 0)
        await settle(window)
        // The cap is 380 for the list itself; macOS 26 counts 8 more points in the split view.
        XCTAssertEqual(try XCTUnwrap(split.arrangedSubviews.first?.frame.width), 380, accuracy: 10)
    }
}
