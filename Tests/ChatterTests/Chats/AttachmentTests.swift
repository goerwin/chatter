import AppKit
import XCTest
@testable import Chatter

@MainActor
final class AttachmentTests: XCTestCase {
    func testAttachedFileIsSentWithTheMessageButSavedOnlyAsAReference() async throws {
        let storage = InMemoryChatStorage()
        let provider = ScriptedProvider()
        let model = ChatsModel(storage: storage, provider: provider)

        model.attach([try temporaryFile("notes.md", contents: Data("# Trip\nPack light".utf8))])
        XCTAssertEqual(model.draftAttachments.map(\.name), ["notes.md"])
        model.draft = "Summarize this"
        model.send()
        await waitUntil { provider.requests.count == 1 }

        XCTAssertEqual(provider.requests[0].last?.content, "<file name=\"notes.md\">\n# Trip\nPack light\n</file>\n\nSummarize this")
        XCTAssertTrue(model.draftAttachments.isEmpty)
        let saved = try XCTUnwrap(storage.chats.first?.messages.first)
        XCTAssertEqual(saved.content, "Summarize this")
        XCTAssertEqual(saved.attachments?.map(\.name), ["notes.md"])
    }

    func testAFileAloneCanBeSentAndNamesTheChat() async throws {
        let provider = ScriptedProvider()
        let model = ChatsModel(storage: InMemoryChatStorage(), provider: provider)

        XCTAssertFalse(model.canSend)
        model.attach([try temporaryFile("todo.txt", contents: Data("Buy milk".utf8))])
        XCTAssertTrue(model.canSend)
        model.send()
        await waitUntil { provider.requests.count == 1 }

        XCTAssertEqual(provider.requests[0].last?.content, "<file name=\"todo.txt\">\nBuy milk\n</file>")
        XCTAssertEqual(model.selectedChat?.title, "todo.txt")
    }

    func testOnlyTextFilesThatArentTooBigCanBeAttached() throws {
        let model = ChatsModel(storage: InMemoryChatStorage(), provider: ScriptedProvider())

        model.attach([
            try temporaryFile("photo.png", contents: Data([0x89, 0x50, 0x4E, 0x47, 0x00, 0x1A])),
            try temporaryFile("huge.log", contents: Data(repeating: 0x61, count: Attachment.maxSize + 1)),
            try temporaryFile("ok.txt", contents: Data("fine".utf8)),
        ])

        XCTAssertEqual(model.draftAttachments.map(\.name), ["ok.txt"])
        let error = try XCTUnwrap(model.attachmentError)
        XCTAssertTrue(error.contains("\u{201C}photo.png\u{201D} can't be read"))
        XCTAssertTrue(error.contains("\u{201C}huge.log\u{201D} is too large"))
    }

    func testWordDocumentsAndPDFsAreSentAsTheirText() async throws {
        let provider = ScriptedProvider()
        let model = ChatsModel(storage: InMemoryChatStorage(), provider: provider)
        let word = try NSAttributedString(string: "Budget is 40k").data(
            from: NSRange(location: 0, length: 13), documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML]
        )

        model.attach([try temporaryFile("budget.docx", contents: word), try temporaryFile("plan.pdf", contents: pdf("Leave on Friday"))])
        XCTAssertNil(model.attachmentError)
        model.send()
        await waitUntil { provider.requests.count == 1 }

        let sent = try XCTUnwrap(provider.requests[0].last?.content)
        XCTAssertTrue(sent.contains("<file name=\"budget.docx\">\nBudget is 40k"), sent)
        XCTAssertTrue(sent.contains("Leave on Friday"), sent)
    }

    func testADocumentWithNoTextIsntAttached() throws {
        let model = ChatsModel(storage: InMemoryChatStorage(), provider: ScriptedProvider())

        model.attach([try temporaryFile("scan.pdf", contents: pdf(""))])

        XCTAssertTrue(model.draftAttachments.isEmpty)
        XCTAssertEqual(model.attachmentError, "\u{201C}scan.pdf\u{201D} has no text to read, like a scanned PDF.")
    }

    /// A one-page PDF showing `text`.
    private func pdf(_ text: String) -> Data {
        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 100))
        view.string = text
        return view.dataWithPDF(inside: view.bounds)
    }

    func testAFileCanBeRemovedFromASentMessageSoLaterRepliesDontSeeIt() async throws {
        let storage = InMemoryChatStorage()
        let provider = ScriptedProvider()
        let model = ChatsModel(storage: storage, provider: provider)
        model.attach([try temporaryFile("broken.txt", contents: Data("junk".utf8)), try temporaryFile("notes.txt", contents: Data("keep".utf8))])
        model.draft = "Read these"
        model.send()
        await waitUntil { provider.requests.count == 1 }
        provider.finish("Done")
        await waitUntil { !model.isGenerating }
        let message = try XCTUnwrap(model.selectedChat?.messages.first)

        model.removeAttachment(try XCTUnwrap(message.attachments?.first).id, from: message.id)
        model.draft = "And now?"
        model.send()
        await waitUntil { provider.requests.count == 2 }

        let sent = provider.requests[1].map(\.content).joined()
        XCTAssertFalse(sent.contains("junk"))
        XCTAssertTrue(sent.contains("keep"))
        XCTAssertEqual(storage.attachments.values.sorted(), ["keep"])
    }

    func testRemovingAMessagesOnlyFileRemovesTheMessage() async throws {
        let provider = ScriptedProvider()
        let model = ChatsModel(storage: InMemoryChatStorage(), provider: provider)
        model.attach([try temporaryFile("broken.txt", contents: Data("junk".utf8))])
        model.send()
        await waitUntil { provider.requests.count == 1 }
        provider.finish("Done")
        await waitUntil { !model.isGenerating }
        let message = try XCTUnwrap(model.selectedChat?.messages.first)

        model.removeAttachment(try XCTUnwrap(message.attachments?.first).id, from: message.id)

        XCTAssertEqual(model.selectedChat?.messages.map(\.content), ["Done"])
    }

    func testRemovingOrDeletingDropsTheFiles() async throws {
        let storage = InMemoryChatStorage()
        let provider = ScriptedProvider()
        let model = ChatsModel(storage: storage, provider: provider)

        model.attach([try temporaryFile("a.txt", contents: Data("A".utf8)), try temporaryFile("b.txt", contents: Data("B".utf8))])
        model.removeDraftAttachment(try XCTUnwrap(model.draftAttachments.first).id)
        XCTAssertEqual(storage.attachments.values.sorted(), ["B"])

        model.send()
        await waitUntil { provider.requests.count == 1 }
        provider.finish("Done")
        await waitUntil { !model.isGenerating }
        model.delete(try XCTUnwrap(model.selectedChatID))
        XCTAssertTrue(storage.attachments.isEmpty)
    }

    func testFilesWaitingInAChatsMessageBoxAreKeptAcrossLaunches() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let storage = FileChatStorage(fileURL: directory.appending(path: "chats.json"))
        var chat = Chat()
        chat.messages = [ChatMessage(role: .user, content: "Hi")]
        try storage.save([chat])
        let model = ChatsModel(storage: storage, provider: ScriptedProvider())
        model.selectedChatID = chat.id
        model.attach([try temporaryFile("plan.md", contents: Data("Step 1".utf8))])
        model.save()

        let relaunched = ChatsModel(storage: storage, provider: ScriptedProvider())
        relaunched.selectedChatID = chat.id
        let attachment = try XCTUnwrap(relaunched.draftAttachments.first)
        XCTAssertEqual(try storage.text(of: attachment), "Step 1")
        let saved = try String(contentsOf: directory.appending(path: "chats.json"), encoding: .utf8)
        XCTAssertFalse(saved.contains("Step 1"), "The chats file points to the file instead of holding its text")
    }

    func testFilesNoChatUsesAreDeletedOnLaunch() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        let storage = FileChatStorage(fileURL: directory.appending(path: "chats.json"))
        let orphan = try storage.addAttachment(try temporaryFile("old.txt", contents: Data("old".utf8)))
        let kept = try storage.addAttachment(try temporaryFile("kept.txt", contents: Data("kept".utf8)))
        var chat = Chat()
        chat.messages = [ChatMessage(role: .user, content: "", attachments: [kept])]
        try storage.save([chat])

        _ = ChatsModel(storage: storage, provider: ScriptedProvider())

        XCTAssertThrowsError(try storage.text(of: orphan))
        XCTAssertEqual(try storage.text(of: kept), "kept")
    }
}
