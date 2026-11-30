import Foundation
import Observation

@MainActor
@Observable
final class ChatsModel {
    /// Most recently updated first.
    private(set) var chats: [Chat] = []
    /// `nil` shows an empty new chat that is created on its first message.
    var selectedChatID: Chat.ID?
    var draft = ""
    private(set) var generatingChatID: Chat.ID?
    private(set) var storageError: String?

    @ObservationIgnored private let storage: any ChatStorage
    @ObservationIgnored private let provider: any AIProvider
    @ObservationIgnored private var generation: Task<Void, Never>?
    @ObservationIgnored private var generatingReplyID: ChatMessage.ID?
    /// Avoids overwriting chats that exist on disk but couldn't be read.
    @ObservationIgnored private var canSave = true

    init(storage: any ChatStorage, provider: any AIProvider) {
        self.storage = storage
        self.provider = provider
        do {
            chats = try storage.load()
                .map { chat in
                    var chat = chat
                    for index in chat.messages.indices where chat.messages[index].status == .generating {
                        chat.messages[index].status = .stopped
                    }
                    return chat
                }
                .sorted { $0.updatedAt > $1.updatedAt }
        } catch {
            canSave = false
            storageError = "Chats couldn't be loaded. New messages won't be saved. \(error.localizedDescription)"
        }
    }

    var selectedChat: Chat? { chats.first { $0.id == selectedChatID } }
    var isGenerating: Bool { generatingChatID != nil }
    var isSelectedChatGenerating: Bool { generatingChatID != nil && generatingChatID == selectedChatID }
    var preparationMessage: String { provider.preparationMessage }

    var canSend: Bool {
        !isGenerating && !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    /// The last reply of the selected chat, when it was stopped or failed.
    var canRetry: Bool {
        guard !isGenerating, let last = selectedChat?.messages.last else { return false }
        return last.role == .assistant && last.status != .complete
    }

    func newChat() {
        selectedChatID = nil
    }

    func send() {
        guard canSend else { return }
        let text = draft
        draft = ""
        let id: Chat.ID
        if let selectedChatID, chats.contains(where: { $0.id == selectedChatID }) {
            id = selectedChatID
        } else {
            let chat = Chat()
            chats.insert(chat, at: 0)
            id = chat.id
            selectedChatID = id
        }
        update(id) { $0.messages.append(ChatMessage(role: .user, content: text)) }
        generateReply(in: id)
    }

    func retry() {
        guard canRetry, let id = selectedChatID else { return }
        update(id) { $0.messages.removeLast() }
        generateReply(in: id)
    }

    func stop() {
        generation?.cancel()
        generation = nil
        generatingReplyID = nil
        guard let id = generatingChatID else { return }
        generatingChatID = nil
        update(id) { chat in
            guard let index = chat.messages.indices.last, chat.messages[index].status == .generating else { return }
            chat.messages[index].status = .stopped
        }
        save()
    }

    func delete(_ id: Chat.ID) {
        if generatingChatID == id { stop() }
        chats.removeAll { $0.id == id }
        if selectedChatID == id { selectedChatID = nil }
        save()
    }

    private func generateReply(in id: Chat.ID) {
        guard let context = chats.first(where: { $0.id == id }).map({ ChatMessage.context($0.messages) }) else { return }
        let reply = ChatMessage(role: .assistant, content: "", status: .generating)
        update(id) { $0.messages.append(reply) }
        generatingChatID = id
        generatingReplyID = reply.id
        save()
        generation = Task { [weak self, provider] in
            do {
                try await provider.generate(messages: context) { text in
                    guard self?.generatingReplyID == reply.id else { return }
                    self?.updateReply(reply.id, in: id) { $0.content = text }
                }
                try Task.checkCancellation()
                self?.finishReply(reply.id, in: id) { message in
                    if message.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                        message.status = .failed
                        message.error = ChatGenerationError.emptyResponse.localizedDescription
                    } else {
                        message.status = .complete
                    }
                }
            } catch is CancellationError {
                // `stop()` already marked the reply.
            } catch {
                self?.finishReply(reply.id, in: id) { message in
                    message.status = .failed
                    message.error = error.localizedDescription
                }
            }
        }
    }

    private func finishReply(_ messageID: ChatMessage.ID, in id: Chat.ID, _ change: (inout ChatMessage) -> Void) {
        guard generatingReplyID == messageID else { return }
        updateReply(messageID, in: id, change)
        generatingChatID = nil
        generatingReplyID = nil
        generation = nil
        save()
    }

    private func updateReply(_ messageID: ChatMessage.ID, in id: Chat.ID, _ change: (inout ChatMessage) -> Void) {
        guard let chatIndex = chats.firstIndex(where: { $0.id == id }),
              let index = chats[chatIndex].messages.firstIndex(where: { $0.id == messageID }) else { return }
        change(&chats[chatIndex].messages[index])
    }

    /// Applies a change and moves the chat to the top of the list.
    private func update(_ id: Chat.ID, _ change: (inout Chat) -> Void) {
        guard let index = chats.firstIndex(where: { $0.id == id }) else { return }
        var chat = chats.remove(at: index)
        change(&chat)
        chat.updatedAt = .now
        chats.insert(chat, at: 0)
    }

    private func save() {
        guard canSave else { return }
        do {
            try storage.save(chats)
            storageError = nil
        } catch {
            storageError = "Chats couldn't be saved. \(error.localizedDescription)"
        }
    }
}
