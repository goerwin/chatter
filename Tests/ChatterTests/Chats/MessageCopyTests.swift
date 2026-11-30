import AppKit
import XCTest
@testable import Chatter

@MainActor
final class MessageCopyTests: XCTestCase {
    func testTheKeyboardCopiesTextOrMarkdownFromTheFocusedMessage() async throws {
        var chat = Chat()
        chat.messages = [
            ChatMessage(role: .user, content: "Keep **this** literal"),
            ChatMessage(role: .assistant, content: "Steep for **2** minutes.\n\n- Taste\n- Adjust"),
        ]
        let model = ChatsModel(storage: InMemoryChatStorage([chat]), provider: ScriptedProvider())
        model.selectedChatID = chat.id
        let pasteboard = NSPasteboard(name: .init("chatter-tests-\(UUID())"))
        let window = await makeWindow(model: model, pasteboard: pasteboard)
        defer { window.close() }
        let messages = try XCTUnwrap(window.contentView?.firstDescendant { $0.identifier == MessageKeyboard.identifier })
        window.makeFirstResponder(messages)
        await settle(window)

        // Focus starts on the latest message.
        await pressKey("c", code: 8, in: window)
        XCTAssertEqual(pasteboard.string(forType: .string), "Steep for 2 minutes.\n\n•\tTaste\n•\tAdjust")
        await pressKey("C", code: 8, modifiers: .shift, in: window)
        XCTAssertEqual(pasteboard.string(forType: .string), "Steep for **2** minutes.\n\n- Taste\n- Adjust")

        await pressKey("", code: 126, in: window)
        await pressKey("c", code: 8, in: window)
        XCTAssertEqual(pasteboard.string(forType: .string), "Keep **this** literal")
    }
}
