import AppKit
import XCTest
@testable import Chatter

@MainActor
final class CopyLastReplyTests: XCTestCase {
    func testCommandCCopiesTheLastReplyUnlessTextIsSelected() async throws {
        var chat = Chat()
        chat.messages = [
            ChatMessage(role: .user, content: "I has a question."),
            ChatMessage(role: .assistant, content: "I have a **question**.", status: .complete),
        ]
        let model = ChatsModel(storage: InMemoryChatStorage([chat]), provider: ScriptedProvider())
        model.selectedChatID = chat.id
        let window = await makeWindow(model: model)
        defer { window.close() }
        let pasteboard = NSPasteboard(name: .init("chatter-tests-\(UUID())"))
        let toaster = Toaster()
        let monitor = CopyLastReply.install(model: model, toaster: toaster, pasteboard: pasteboard)
        defer { NSEvent.removeMonitor(monitor) }
        let input = try composer(in: window)

        // Text selected in the composer: ⌘C copies that, as usual.
        window.makeFirstResponder(input)
        input.insertText("draft", replacementRange: input.selectedRange())
        input.setSelectedRange(NSRange(location: 0, length: 5))
        await pressKey("c", code: 8, modifiers: .command, in: window)
        XCTAssertNil(pasteboard.string(forType: .string))
        XCTAssertNil(toaster.message)

        // Nothing selected: ⌘C copies the last reply as readable text, and says so.
        input.setSelectedRange(NSRange(location: 5, length: 0))
        await pressKey("c", code: 8, modifiers: .command, in: window)
        XCTAssertEqual(pasteboard.string(forType: .string), "I have a question.")
        XCTAssertEqual(toaster.message, "Copied last reply")

        // ⌘⇧C copies its Markdown.
        await pressKey("C", code: 8, modifiers: [.command, .shift], in: window)
        XCTAssertEqual(pasteboard.string(forType: .string), "I have a **question**.")
        XCTAssertEqual(toaster.message, "Copied last reply as Markdown")
    }

    func testTheChatYouHadOpenOpensAgain() {
        let chats = [Chat(), Chat()]
        let storage = InMemoryChatStorage(chats)
        var remembered: Chat.ID?
        let model = ChatsModel(storage: storage, lastSelection: ModelSelection(), openChatID: chats[1].id) { _, _ in ScriptedProvider() }
        XCTAssertEqual(model.selectedChatID, chats[1].id)
        model.onOpenChatChange = { remembered = $0 }
        model.selectedChatID = chats[0].id
        XCTAssertEqual(remembered, chats[0].id)

        let deleted = ChatsModel(storage: storage, lastSelection: ModelSelection(), openChatID: UUID()) { _, _ in ScriptedProvider() }
        XCTAssertNil(deleted.selectedChatID, "A chat that no longer exists opens a new chat")
    }

    func testInstructionsShowAboveTheMessagesAndTabAndSpaceExpandThem() async throws {
        var chat = Chat()
        chat.instructions = "Fix grammar.\nReturn only the corrected text."
        chat.messages = [ChatMessage(role: .user, content: "I has a question.")]
        let model = ChatsModel(storage: InMemoryChatStorage([chat]), provider: ScriptedProvider())
        model.selectedChatID = chat.id
        let window = await makeWindow(model: model)
        defer { window.close() }
        let monitor = FocusCycle.installTabKeys()
        defer { NSEvent.removeMonitor(monitor) }
        let strip = try XCTUnwrap(window.contentView?.firstDescendant { $0.accessibilityLabel() == "Instructions" })
        XCTAssertEqual(strip.accessibilityValue() as? Int, 0, "Collapsed at first")

        window.makeFirstResponder(try composer(in: window))
        for _ in 0..<4 where window.firstResponder !== strip {
            await pressKey("\t", code: 48, in: window)
        }
        XCTAssertTrue(window.firstResponder === strip, "Tab reaches the instructions")
        await pressKey(" ", code: 49, in: window)
        await settle(window)
        XCTAssertEqual(strip.accessibilityValue() as? Int, 1, "Space expands them")
    }
}
