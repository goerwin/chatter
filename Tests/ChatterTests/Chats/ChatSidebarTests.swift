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
}
