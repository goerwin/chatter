import AppKit
import Foundation
import XCTest
@testable import Chatter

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

    func testAFastReplyRedrawsAFewTimesAndStillShowsItsLastText() async {
        let provider = ScriptedProvider()
        let model = ChatsModel(storage: InMemoryChatStorage(), provider: provider)
        model.draft = "Tell me a story"
        model.send()
        await waitUntil { provider.requests.count == 1 }

        let redraws = RedrawCounter(model)
        for length in 1...100 { provider.update(String(repeating: "a", count: length)) }
        // The model pauses here, so nothing else arrives to push the last text out.
        await waitUntil { model.selectedChat?.messages.last?.content.count == 100 }
        XCTAssertLessThan(redraws.count, 20)
    }

    func testStoppingOrFinishingKeepsTextThatWasntShownYet() async {
        let provider = ScriptedProvider()
        let storage = InMemoryChatStorage()
        let model = ChatsModel(storage: storage, provider: provider)
        for (index, stops) in [true, false].enumerated() {
            model.newChat()
            model.draft = "Tell me a story"
            model.send()
            await waitUntil { provider.requests.count == index + 1 }
            provider.update("Once")
            await waitUntil { model.selectedChat?.messages.last?.content == "Once" }
            provider.update("Once upon a time")
            // Long enough to arrive, too soon to show.
            try? await Task.sleep(for: .milliseconds(5))
            if stops { model.stop() } else { provider.finish("Once upon a time") }
            await waitUntil { !model.isGenerating }
            XCTAssertEqual(model.selectedChat?.messages.last?.content, "Once upon a time")
            XCTAssertEqual(storage.chats.first?.messages.last?.content, "Once upon a time")
        }
    }

    func testFailedReplyShowsTheErrorAndCanBeRetried() async {
        let provider = ScriptedProvider()
        provider.failure = ChatGenerationError.failed("The model couldn't answer.")
        let model = ChatsModel(storage: InMemoryChatStorage(), provider: provider)
        model.draft = "Hi"
        model.send()
        await waitUntil { !model.isGenerating }
        XCTAssertEqual(model.selectedChat?.messages.last?.status, .failed)
        XCTAssertEqual(model.selectedChat?.messages.last?.error, "The model couldn't answer.")
        XCTAssertTrue(model.canRetry)

        provider.failure = nil
        model.retry()
        await waitUntil { provider.requests.count == 2 }
        provider.finish("Hello")
        await waitUntil { !model.isGenerating }
        XCTAssertEqual(model.selectedChat?.messages.last?.content, "Hello")
    }

    func testOnlySetupErrorsOfferToOpenSettings() async {
        let provider = ScriptedProvider()
        provider.failure = APIRequest.missingKey(Account(id: "work", name: "Work", kind: .openai))
        let model = ChatsModel(storage: InMemoryChatStorage(), provider: provider)
        model.draft = "Hi"
        model.send()
        await waitUntil { !model.isGenerating }
        XCTAssertEqual(model.selectedChat?.messages.last?.errorFix, .modelSettings)

        provider.failure = ChatGenerationError.failed("Something broke. Check Settings › Models.")
        model.retry()
        await waitUntil { !model.isGenerating }
        XCTAssertEqual(model.selectedChat?.messages.last?.error, "Something broke. Check Settings › Models.")
        XCTAssertNil(model.selectedChat?.messages.last?.errorFix, "Naming the page isn't enough")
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

    func testMessagesSentWhileReplyingWaitAndThenGoTogether() async {
        let provider = ScriptedProvider()
        let model = ChatsModel(storage: InMemoryChatStorage(), provider: provider)
        model.draft = "One"
        model.send()
        await waitUntil { provider.requests.count == 1 }
        for text in ["Two", "Three"] {
            model.draft = text
            model.send()
        }
        XCTAssertEqual(model.queuedMessages.map(\.content), ["Two", "Three"])
        XCTAssertEqual(provider.requests.count, 1)

        provider.finish("Reply one")
        await waitUntil { provider.requests.count == 2 }
        XCTAssertEqual(provider.requests[1].map(\.content), ["One", "Reply one", "Two\n\nThree"])
        XCTAssertTrue(model.queuedMessages.isEmpty)
        provider.finish("Reply two")
        await waitUntil { !model.isGenerating }
        XCTAssertEqual(model.selectedChat?.messages.map(\.content), ["One", "Reply one", "Two", "Three", "Reply two"])
    }

    func testInterruptingStopsTheReplyAndSendsRightAway() async {
        let provider = ScriptedProvider()
        let model = ChatsModel(storage: InMemoryChatStorage(), provider: provider)
        model.draft = "Write a long story"
        model.send()
        await waitUntil { provider.requests.count == 1 }
        provider.update("Once upon")
        await waitUntil { model.selectedChat?.messages.last?.content == "Once upon" }

        model.draft = "Make it short"
        model.send(interrupting: true)
        await waitUntil { provider.requests.count == 2 }
        XCTAssertEqual(provider.requests[1].map(\.content), ["Write a long story", "Once upon", "Make it short"])
        XCTAssertEqual(model.selectedChat?.messages[1].status, .stopped)
    }

    func testQueuedChatsAreAnsweredInTheOrderTheyAsked() async {
        let provider = ScriptedProvider()
        let model = ChatsModel(storage: InMemoryChatStorage(), provider: provider)
        model.draft = "Chat A"
        model.send()
        await waitUntil { provider.requests.count == 1 }
        for text in ["Chat B", "Chat C"] {
            model.newChat()
            model.draft = text
            model.send()
        }
        XCTAssertEqual(model.chats.count, 3)

        provider.finish("A done")
        await waitUntil { provider.requests.count == 2 }
        XCTAssertEqual(provider.requests[1].map(\.content), ["Chat B"])
        provider.finish("B done")
        await waitUntil { provider.requests.count == 3 }
        XCTAssertEqual(provider.requests[2].map(\.content), ["Chat C"])
    }

    func testRemovedQueuedMessagesAreNeverSentAndStopSendsTheRest() async {
        let provider = ScriptedProvider()
        let model = ChatsModel(storage: InMemoryChatStorage(), provider: provider)
        model.draft = "One"
        model.send()
        await waitUntil { provider.requests.count == 1 }
        for text in ["Keep", "Drop"] {
            model.draft = text
            model.send()
        }
        model.removeQueued(model.queuedMessages[1].id)

        model.stop()
        await waitUntil { provider.requests.count == 2 }
        // The stopped reply had no text yet, so both user messages go as one turn.
        XCTAssertEqual(provider.requests[1].map(\.content), ["One\n\nKeep"])
    }

    func testPreviousAndNextChatStayWithinTheList() async {
        let model = ChatsModel(storage: InMemoryChatStorage((1...3).map { _ in Chat() }), provider: ScriptedProvider())
        let ids = model.chats.map(\.id)
        model.selectChat(offset: 1)
        XCTAssertEqual(model.selectedChatID, ids[0])
        for _ in 1...3 { model.selectChat(offset: 1) }
        XCTAssertEqual(model.selectedChatID, ids[2])
        model.selectChat(offset: -1)
        XCTAssertEqual(model.selectedChatID, ids[1])
        model.newChat()
        model.selectChat(offset: -1)
        XCTAssertEqual(model.selectedChatID, ids[2])
    }

    func testEachChatKeepsItsOwnDraftAcrossSwitchesAndRestarts() throws {
        var first = Chat(), second = Chat()
        first.messages = [ChatMessage(role: .user, content: "First")]
        second.messages = [ChatMessage(role: .user, content: "Second")]
        let storage = InMemoryChatStorage([first, second])
        let model = ChatsModel(storage: storage, provider: ScriptedProvider())

        model.selectedChatID = first.id
        model.draft = "Half-written reply to first"
        model.selectedChatID = second.id
        XCTAssertEqual(model.draft, "")
        model.draft = "Something for second"
        model.newChat()
        XCTAssertEqual(model.draft, "")
        model.draft = "A brand new question"
        model.selectedChatID = first.id
        XCTAssertEqual(model.draft, "Half-written reply to first")
        model.newChat()
        XCTAssertEqual(model.draft, "A brand new question")

        let reopened = ChatsModel(storage: InMemoryChatStorage(storage.chats), provider: ScriptedProvider())
        reopened.selectedChatID = second.id
        XCTAssertEqual(reopened.draft, "Something for second")
    }

    func testRenamingKeepsThePlaceAndAnEmptyNameGoesBackToTheFirstLine() {
        var first = Chat(), second = Chat()
        first.messages = [ChatMessage(role: .user, content: "Plan the trip\nwith details")]
        second.messages = [ChatMessage(role: .user, content: "Other")]
        first.updatedAt = .now
        second.updatedAt = .distantPast
        let storage = InMemoryChatStorage([first, second])
        let model = ChatsModel(storage: storage, provider: ScriptedProvider())

        model.rename(second.id, to: "  Groceries  ")
        XCTAssertEqual(model.chats.map(\.title), ["Plan the trip", "Groceries"], "Renaming doesn't reorder")
        XCTAssertEqual(storage.chats.last?.name, "Groceries")
        model.rename(second.id, to: " ")
        XCTAssertEqual(model.chats.last?.title, "Other")
    }

    func testDeletingAsksFirstWithCommandDToDeleteAndEscapeToCancel() {
        let alert = DeleteConfirmation.alert(for: "Plan the trip")
        XCTAssertEqual(alert.messageText, "Delete \u{201C}Plan the trip\u{201D}?")
        let delete = alert.buttons[0], cancel = alert.buttons[1]
        XCTAssertEqual(delete.title, "Delete")
        XCTAssertTrue(delete.hasDestructiveAction)
        XCTAssertEqual(delete.keyEquivalent, "d")
        XCTAssertEqual(delete.keyEquivalentModifierMask, .command)
        XCTAssertEqual(cancel.title, "Cancel")
        XCTAssertEqual(cancel.keyEquivalent, "\u{1B}")
    }
}

@MainActor
final class OpenChatByPlaceTests: XCTestCase {
    func testCommandNumberOpensThatChatInTheSidebar() throws {
        let chats = (1...3).map { index -> Chat in
            var chat = Chat()
            chat.messages = [ChatMessage(role: .user, content: "Chat \(index)")]
            chat.updatedAt = Date(timeIntervalSince1970: Double(10 - index))
            return chat
        }
        let model = ChatsModel(storage: InMemoryChatStorage(chats), provider: ScriptedProvider())
        model.openChat(at: 3)
        XCTAssertEqual(model.selectedChat?.title, "Chat 3")
        model.openChat(at: 1)
        XCTAssertEqual(model.selectedChat?.title, "Chat 1")
        model.openChat(at: 9)
        XCTAssertEqual(model.selectedChat?.title, "Chat 1", "No ninth chat: nothing changes")

        XCTAssertEqual(Config().shortcuts(for: .openChat(2)).first?.text, "cmd+2")
        let config = try Config.parse(Data(#"{ "shortcuts": { "Chat: Chat 2": "alt+2" } }"#.utf8))
        XCTAssertEqual(config.shortcuts(for: .openChat(2)).first?.text, "alt+2")
    }
}

/// Counts how often the chats change, since each change redraws the window.
@MainActor
private final class RedrawCounter {
    private(set) var count = 0
    private let model: ChatsModel

    init(_ model: ChatsModel) {
        self.model = model
        watch()
    }

    private func watch() {
        withObservationTracking { _ = model.chats } onChange: { [weak self] in
            MainActor.assumeIsolated {
                self?.count += 1
                self?.watch()
            }
        }
    }
}
