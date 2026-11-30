import Foundation
import XCTest
@testable import Floater

@MainActor
final class ChatsModelTests: XCTestCase {
    func testFirstMessageCreatesASavedChatAndFollowUpsSendTheWholeConversation() async throws {
        let provider = ScriptedProvider()
        let storage = InMemoryChatStorage()
        let model = ChatsModel(storage: storage, provider: provider)
        XCTAssertNil(model.selectedChat)

        model.draft = "How many members in Monty Python?\nThanks"
        model.send()
        XCTAssertEqual(model.draft, "")
        XCTAssertEqual(model.selectedChat?.title, "How many members in Monty Python?")
        await waitUntil { provider.requests.count == 1 }
        provider.finish("Six.")
        await waitUntil { !model.isGenerating }

        model.draft = "Name them"
        model.send()
        await waitUntil { provider.requests.count == 2 }
        XCTAssertEqual(provider.requests[1].map(\.role), [.user, .assistant, .user])
        XCTAssertEqual(provider.requests[1].map(\.content), ["How many members in Monty Python?\nThanks", "Six.", "Name them"])
        provider.finish("Graham, John, Eric, Terry, Terry, Michael.")
        await waitUntil { !model.isGenerating }

        XCTAssertEqual(storage.chats.count, 1)
        XCTAssertEqual(storage.chats[0].messages.map(\.status), [.complete, .complete, .complete, .complete])
    }

    func testNewestActivityMovesAChatToTheTop() async {
        let provider = ScriptedProvider()
        let model = ChatsModel(storage: InMemoryChatStorage(), provider: provider)
        for (index, text) in ["First", "Second"].enumerated() {
            model.newChat()
            model.draft = text
            model.send()
            await waitUntil { provider.requests.count == index + 1 }
            provider.finish("Reply")
            await waitUntil { !model.isGenerating }
        }
        XCTAssertEqual(model.chats.map(\.title), ["Second", "First"])

        model.selectedChatID = model.chats[1].id
        model.draft = "More"
        model.send()
        XCTAssertEqual(model.chats.map(\.title), ["First", "Second"])
    }

    func testStopKeepsThePartialReplyAndRetryReplacesIt() async {
        let provider = ScriptedProvider()
        let storage = InMemoryChatStorage()
        let model = ChatsModel(storage: storage, provider: provider)
        model.draft = "Tell me a story"
        model.send()
        await waitUntil { provider.requests.count == 1 }
        provider.update("Once upon")
        await waitUntil { model.selectedChat?.messages.last?.content == "Once upon" }
        XCTAssertFalse(model.canSend)

        model.stop()
        XCTAssertEqual(model.selectedChat?.messages.last?.status, .stopped)
        XCTAssertEqual(storage.chats.first?.messages.last?.content, "Once upon")
        XCTAssertTrue(model.canRetry)

        model.retry()
        await waitUntil { provider.requests.count == 2 }
        XCTAssertEqual(provider.requests[1].map(\.content), ["Tell me a story"])
        provider.finish("Once upon a time.")
        await waitUntil { !model.isGenerating }
        XCTAssertEqual(model.selectedChat?.messages.map(\.content), ["Tell me a story", "Once upon a time."])
        XCTAssertFalse(model.canRetry)
    }

    func testFailedReplyShowsTheErrorAndCanBeRetried() async {
        let provider = ScriptedProvider()
        provider.failure = ChatGenerationError.runnerFailed
        let model = ChatsModel(storage: InMemoryChatStorage(), provider: provider)
        model.draft = "Hi"
        model.send()
        await waitUntil { !model.isGenerating }
        XCTAssertEqual(model.selectedChat?.messages.last?.status, .failed)
        XCTAssertEqual(model.selectedChat?.messages.last?.error, ChatGenerationError.runnerFailed.localizedDescription)
        XCTAssertTrue(model.canRetry)

        provider.failure = nil
        model.retry()
        await waitUntil { provider.requests.count == 2 }
        provider.finish("Hello")
        await waitUntil { !model.isGenerating }
        XCTAssertEqual(model.selectedChat?.messages.last?.content, "Hello")
    }

    func testDeletingTheReplyingChatStopsItAndStartsANewChat() async {
        let provider = ScriptedProvider()
        let storage = InMemoryChatStorage()
        let model = ChatsModel(storage: storage, provider: provider)
        model.draft = "Hi"
        model.send()
        await waitUntil { provider.requests.count == 1 }
        let id = model.selectedChatID!

        model.delete(id)
        XCTAssertFalse(model.isGenerating)
        XCTAssertNil(model.selectedChatID)
        XCTAssertTrue(model.chats.isEmpty)
        XCTAssertTrue(storage.chats.isEmpty)
        provider.finish("Late reply")
        await Task.yield()
        XCTAssertTrue(model.chats.isEmpty)
    }

    func testRepliesInterruptedByQuittingLoadAsStopped() throws {
        var chat = Chat()
        chat.messages = [ChatMessage(role: .user, content: "Hi"), ChatMessage(role: .assistant, content: "Hel", status: .generating)]
        let model = ChatsModel(storage: InMemoryChatStorage([chat]), provider: ScriptedProvider())
        model.selectedChatID = chat.id
        XCTAssertEqual(model.selectedChat?.messages.last?.status, .stopped)
        XCTAssertTrue(model.canRetry)
    }

    func testUnreadableChatsAreNeverOverwritten() async {
        let storage = InMemoryChatStorage()
        storage.loadError = CocoaError(.fileReadCorruptFile)
        let provider = ScriptedProvider()
        let model = ChatsModel(storage: storage, provider: provider)
        XCTAssertNotNil(model.storageError)
        model.draft = "Hi"
        model.send()
        await waitUntil { provider.requests.count == 1 }
        provider.finish("Hello")
        await waitUntil { !model.isGenerating }
        XCTAssertEqual(storage.saveCount, 0)
    }

    func testFileStorageKeepsChatsAcrossLaunches() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        let storage = FileChatStorage(fileURL: directory.appending(path: "chats.json"))
        XCTAssertEqual(try storage.load(), [])
        var chat = Chat()
        chat.messages = [ChatMessage(role: .user, content: "Hi")]
        try storage.save([chat])
        XCTAssertEqual(try storage.load(), [chat])
        let permissions = try FileManager.default.attributesOfItem(atPath: storage.fileURL.path)[.posixPermissions] as? Int
        XCTAssertEqual(permissions, 0o600)
    }
}
