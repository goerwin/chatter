import Foundation
import Observation

@MainActor
@Observable
final class ChatsModel {
    /// Most recently updated first.
    private(set) var chats: [Chat] = []
    /// `nil` shows an empty new chat that is created on its first message.
    var selectedChatID: Chat.ID? {
        didSet { if selectedChatID != oldValue { save(); onOpenChatChange(selectedChatID) } }
    }
    /// Remembers the open chat across launches.
    @ObservationIgnored var onOpenChatChange: (Chat.ID?) -> Void = { _ in }

    /// The message box's text for the selected chat. Each chat keeps its own; they live
    /// apart from `chats` so typing doesn't redraw the chat list.
    var draft: String {
        get { selectedChatID.flatMap { drafts[$0] } ?? (selectedChat == nil ? newChatDraft : "") }
        set {
            if let selectedChatID, selectedChat != nil { drafts[selectedChatID] = newValue } else { newChatDraft = newValue }
        }
    }
    private var drafts: [Chat.ID: String] = [:]
    private var newChatDraft = ""
    /// The files attached in the selected chat's message box, kept per chat like `draft`.
    private(set) var draftAttachments: [Attachment] {
        get { selectedChatID.flatMap { attachmentDrafts[$0] } ?? (selectedChat == nil ? newChatAttachments : []) }
        set {
            if let selectedChatID, selectedChat != nil { attachmentDrafts[selectedChatID] = newValue } else { newChatAttachments = newValue }
        }
    }
    private var attachmentDrafts: [Chat.ID: [Attachment]] = [:]
    private var newChatAttachments: [Attachment] = []
    /// Why the last files you attached couldn't be added.
    private(set) var attachmentError: String?
    private(set) var generatingChatID: Chat.ID?
    private(set) var storageError: String?

    @ObservationIgnored private let storage: any ChatStorage
    /// Makes the provider for a chat's model and its own instructions.
    @ObservationIgnored private let makeProvider: @MainActor (ModelSelection, String?) -> any AIProvider
    @ObservationIgnored private let defaultSelection: @MainActor () -> ModelSelection?
    /// The model and effort used last; new chats start with it.
    private(set) var lastSelection: ModelSelection
    /// Remembers `lastSelection` across launches.
    @ObservationIgnored var onSelectionChange: (ModelSelection) -> Void = { _ in }
    @ObservationIgnored private var generation: Task<Void, Never>?
    @ObservationIgnored private var generatingReplyID: ChatMessage.ID?
    /// The reply's newest text, while it waits to be shown (see `stream`).
    @ObservationIgnored private var unshownText: String?
    /// Queued message IDs, oldest first, so chats are answered in the order they asked.
    @ObservationIgnored private var queueOrder: [ChatMessage.ID] = []
    /// Avoids overwriting chats that exist on disk but couldn't be read.
    @ObservationIgnored private var canSave = true

    /// Every chat answers with `provider`.
    convenience init(storage: any ChatStorage, provider: any AIProvider) {
        self.init(storage: storage, lastSelection: ModelSelection()) { _, _ in provider }
    }

    /// Each chat answers with the provider for its own model and effort.
    /// - Parameter defaultSelection: the model and effort from Settings for chats that other
    ///   apps start, if any.
    init(
        storage: any ChatStorage, lastSelection: ModelSelection, openChatID: Chat.ID? = nil,
        defaultSelection: @escaping @MainActor () -> ModelSelection? = { nil },
        makeProvider: @escaping @MainActor (ModelSelection, String?) -> any AIProvider
    ) {
        self.storage = storage
        self.defaultSelection = defaultSelection
        self.lastSelection = lastSelection
        self.makeProvider = makeProvider
        do {
            chats = try storage.load()
                .map { chat in
                    var chat = chat
                    for index in chat.messages.indices {
                        switch chat.messages[index].status {
                        case .generating: chat.messages[index].status = .stopped
                        case .queued: chat.messages[index].status = .complete
                        default: break
                        }
                    }
                    return chat
                }
                .sorted { $0.updatedAt > $1.updatedAt }
            drafts = Dictionary(uniqueKeysWithValues: chats.filter { !$0.draft.isEmpty }.map { ($0.id, $0.draft) })
            attachmentDrafts = chats.reduce(into: [:]) { $0[$1.id] = $1.draftAttachments }
            removeUnusedAttachments()
        } catch {
            canSave = false
            storageError = "Chats couldn't be loaded. New messages won't be saved. \(error.localizedDescription)"
        }
        // The chat you had open last time, if it still exists.
        if let openChatID, chats.contains(where: { $0.id == openChatID }) { selectedChatID = openChatID }
    }

    var selectedChat: Chat? { chats.first { $0.id == selectedChatID } }
    var isGenerating: Bool { generatingChatID != nil }
    var isSelectedChatGenerating: Bool { generatingChatID != nil && generatingChatID == selectedChatID }
    /// The selected chat's model and effort, or the new chat's. Choosing one also makes it
    /// the default for new chats.
    var selection: ModelSelection {
        get { selectedChat.map(modelSelection) ?? lastSelection }
        set {
            if let index = chats.firstIndex(where: { $0.id == selectedChatID }) {
                chats[index].model = newValue
                save()
            }
            lastSelection = newValue
            onSelectionChange(newValue)
        }
    }

    /// The model and effort a chat answers with: its own, or the one used last.
    func modelSelection(of chat: Chat) -> ModelSelection {
        chat.model ?? lastSelection
    }

    var canSend: Bool {
        !draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !draftAttachments.isEmpty
    }

    /// Adds files to the message box. Files that can't be read as text, or are too big, are
    /// left out, and `attachmentError` says why.
    func attach(_ files: [URL]) {
        var errors: [String] = []
        for file in files {
            do {
                draftAttachments.append(try storage.addAttachment(file))
            } catch {
                errors.append(error.localizedDescription)
            }
        }
        attachmentError = errors.isEmpty ? nil : errors.joined(separator: "\n")
        save()
    }

    /// The file's kept copy, to show in Finder.
    func fileURL(of attachment: Attachment) -> URL? {
        storage.fileURL(of: attachment)
    }

    /// Takes a file out of a sent message, so later replies don't see it, and deletes it.
    /// A message left with no text and no files goes away too. The chat keeps its place.
    func removeAttachment(_ id: Attachment.ID, from messageID: ChatMessage.ID) {
        guard let chatIndex = chats.firstIndex(where: { $0.messages.contains { $0.id == messageID } }),
              let index = chats[chatIndex].messages.firstIndex(where: { $0.id == messageID }) else { return }
        var message = chats[chatIndex].messages[index]
        let remaining = (message.attachments ?? []).filter { $0.id != id }
        message.attachments = remaining.isEmpty ? nil : remaining
        if remaining.isEmpty && message.content.isEmpty {
            chats[chatIndex].messages.remove(at: index)
            queueOrder.removeAll { $0 == messageID }
        } else {
            chats[chatIndex].messages[index] = message
        }
        save()
        removeUnusedAttachments()
    }

    func removeDraftAttachment(_ id: Attachment.ID) {
        draftAttachments.removeAll { $0.id == id }
        attachmentError = nil
        save()
        removeUnusedAttachments()
    }

    /// Messages in the selected chat waiting for the current reply to finish.
    var queuedMessages: [ChatMessage] {
        selectedChat?.messages.filter { $0.status == .queued } ?? []
    }

    /// When nothing is replying and the selected chat ends without a finished reply.
    var canRetry: Bool {
        guard !isGenerating, let last = selectedChat?.messages.last else { return false }
        return last.role == .user || last.status != .complete
    }

    func newChat() {
        selectedChatID = nil
    }

    /// Selects the chat `offset` rows away in the sidebar, staying within the list.
    func selectChat(offset: Int) {
        guard !chats.isEmpty else { return }
        let current = chats.firstIndex { $0.id == selectedChatID } ?? (offset > 0 ? -1 : chats.count)
        selectedChatID = chats[min(chats.count - 1, max(0, current + offset))].id
    }

    /// The selected chat's latest finished reply: what ⌘C copies when no text is selected.
    var lastReply: ChatMessage? {
        selectedChat?.messages.last { $0.role == .assistant && $0.status == .complete && !$0.content.isEmpty }
    }

    /// Opens the chat at `place` in the sidebar, counting from 1. Nothing if there's none.
    func openChat(at place: Int) {
        guard chats.indices.contains(place - 1) else { return }
        selectedChatID = chats[place - 1].id
    }

    /// Sends the draft. While a reply is being written, the draft waits in a queue,
    /// unless `interrupting` stops that reply to send it right away.
    func send(interrupting: Bool = false) {
        guard canSend else { return }
        let text = draft
        let attachments = draftAttachments
        draft = ""
        draftAttachments = []
        attachmentError = nil
        let id: Chat.ID
        if let selectedChatID, chats.contains(where: { $0.id == selectedChatID }) {
            id = selectedChatID
        } else {
            id = makeChat()
            selectedChatID = id
        }
        send(text, attachments: attachments, to: id, interrupting: interrupting)
    }

    /// A message from another app (`Chatter send`): opens the chat it names, or a new one,
    /// and sends the message there like you would.
    func receive(_ request: ChatRequest) {
        let id: Chat.ID
        if let name = request.chat, let existing = chats.first(where: { $0.name == name }) {
            id = existing.id
            if request.replace {
                if generatingChatID == id { stopGeneration() }
                queueOrder.removeAll { queued in existing.messages.contains { $0.id == queued } }
                update(id) { chat in
                    chat.messages = []
                    chat.instructions = request.instructions
                    chat.model = selection(for: request)
                }
                save()
                removeUnusedAttachments()
            } else if request.model != nil {
                update(id) { $0.model = selection(for: request, current: $0.model) }
            }
        } else {
            id = makeChat(name: request.chat, instructions: request.instructions)
            update(id) { $0.model = selection(for: request) }
        }
        selectedChatID = id
        send(request.message, to: id, interrupting: false)
    }

    /// The model and effort for a chat another app sends to: what it asked for, then Settings'
    /// default, then the one you used last. `current` is the chat's own, which a request that
    /// names no model keeps.
    private func selection(for request: ChatRequest, current: ModelSelection? = nil) -> ModelSelection {
        let fallback = current
            ?? defaultSelection().map { ModelSelection(key: $0.key ?? lastSelection.key, effort: $0.effort) }
            ?? lastSelection
        guard let requested = request.model else { return fallback }
        guard requested.key != nil else { return ModelSelection(key: fallback.key, effort: requested.effort ?? fallback.effort) }
        return requested
    }

    private func makeChat(name: String? = nil, instructions: String? = nil) -> Chat.ID {
        var chat = Chat()
        chat.model = lastSelection
        chat.name = name
        chat.instructions = instructions
        chats.insert(chat, at: 0)
        return chat.id
    }

    private func send(_ text: String, attachments: [Attachment] = [], to id: Chat.ID, interrupting: Bool) {
        let message = ChatMessage(role: .user, content: text, attachments: attachments, status: .queued)
        queueOrder.append(message.id)
        update(id) { $0.messages.append(message) }
        if isGenerating, interrupting {
            stopGeneration()
            // The interrupted chat goes first, ahead of other chats' queues.
            sendQueued(in: id)
        } else if isGenerating {
            save()
        } else {
            sendQueued(in: id)
        }
    }

    func removeQueued(_ messageID: ChatMessage.ID) {
        guard let id = chats.first(where: { $0.messages.contains { $0.id == messageID && $0.status == .queued } })?.id,
              let index = chats.firstIndex(where: { $0.id == id }) else { return }
        chats[index].messages.removeAll { $0.id == messageID }
        queueOrder.removeAll { $0 == messageID }
        save()
        removeUnusedAttachments()
    }

    func retry() {
        guard canRetry, let id = selectedChatID else { return }
        update(id) { chat in
            if chat.messages.last?.role == .assistant { chat.messages.removeLast() }
        }
        generateReply(in: id)
    }

    /// Stops the current reply, then sends any queued messages.
    func stop() {
        guard isGenerating else { return }
        stopGeneration()
        sendNextQueued()
    }

    /// Names a chat. An empty name goes back to the automatic one (its first line).
    /// Renaming doesn't move the chat in the list.
    func rename(_ id: Chat.ID, to name: String) {
        guard let index = chats.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        chats[index].name = trimmed.isEmpty ? nil : trimmed
        save()
    }

    func delete(_ id: Chat.ID) {
        let wasGenerating = generatingChatID == id
        if wasGenerating { stopGeneration() }
        chats.removeAll { $0.id == id }
        drafts[id] = nil
        attachmentDrafts[id] = nil
        if selectedChatID == id { selectedChatID = nil }
        save()
        removeUnusedAttachments()
        if wasGenerating { sendNextQueued() }
    }

    /// Deletes the files of deleted chats and messages. Nothing, if chats couldn't be loaded,
    /// since their files may still be in use.
    private func removeUnusedAttachments() {
        guard canSave else { return }
        let used = chats.flatMap { $0.messages.flatMap { $0.attachments ?? [] } }
            + attachmentDrafts.values.joined() + newChatAttachments
        storage.removeAttachments(except: Set(used.map(\.id)))
    }

    /// A message as the model reads it: its files' text, then what you wrote.
    private func withFiles(_ message: ChatMessage) -> ChatMessage {
        guard let attachments = message.attachments else { return message }
        var message = message
        message.content = Attachment.messageText(message.content, files: attachments.map { attachment in
            (attachment.name, Result { try storage.text(of: attachment) })
        })
        return message
    }

    private func stopGeneration() {
        generation?.cancel()
        generation = nil
        showUnshownText()
        if let id = generatingChatID, let replyID = generatingReplyID {
            updateReply(replyID, in: id) { $0.status = .stopped }
        }
        generatingChatID = nil
        generatingReplyID = nil
        save()
    }

    /// Sends the queued messages of the chat that queued first, if any.
    private func sendNextQueued() {
        for messageID in queueOrder {
            if let chat = chats.first(where: { $0.messages.contains { $0.id == messageID } }) {
                sendQueued(in: chat.id)
                return
            }
        }
        queueOrder = []
    }

    private func sendQueued(in id: Chat.ID) {
        update(id) { chat in
            for index in chat.messages.indices where chat.messages[index].status == .queued {
                chat.messages[index].status = .complete
                queueOrder.removeAll { $0 == chat.messages[index].id }
            }
        }
        generateReply(in: id)
    }

    private func generateReply(in id: Chat.ID) {
        guard let chat = chats.first(where: { $0.id == id }) else { return }
        let context = ChatMessage.context(chat.messages.map(withFiles))
        // The chat's own model, even if another chat is selected by the time it answers.
        let provider = makeProvider(modelSelection(of: chat), chat.instructions)
        let reply = ChatMessage(role: .assistant, content: "", status: .generating)
        update(id) { $0.messages.append(reply) }
        generatingChatID = id
        generatingReplyID = reply.id
        save()
        generation = Task { [weak self, provider] in
            do {
                try await provider.generate(messages: context) { text in
                    guard self?.generatingReplyID == reply.id else { return }
                    self?.stream(text)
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
                    message.errorFix = (error as? ChatGenerationError)?.fix
                }
            }
        }
    }

    /// Shows the reply's text as it grows, at most 20 times a second: each time redraws the
    /// whole reply, and fast models send text far more often. The wait starts when text
    /// arrives, not when the last one was shown, so slow redraws of long replies don't use it up.
    private func stream(_ text: String) {
        let isWaiting = unshownText != nil
        unshownText = text
        guard !isWaiting else { return }
        Task {
            try? await Task.sleep(for: .milliseconds(50))
            showUnshownText()
        }
    }

    private func showUnshownText() {
        guard let text = unshownText, let id = generatingChatID, let replyID = generatingReplyID else { return }
        unshownText = nil
        updateReply(replyID, in: id) { $0.content = text }
    }

    private func finishReply(_ messageID: ChatMessage.ID, in id: Chat.ID, _ change: (inout ChatMessage) -> Void) {
        guard generatingReplyID == messageID else { return }
        showUnshownText()
        updateReply(messageID, in: id, change)
        generatingChatID = nil
        generatingReplyID = nil
        generation = nil
        save()
        sendNextQueued()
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

    /// Saves everything, drafts included. The app also calls it before it quits.
    func save() {
        guard canSave else { return }
        do {
            try storage.save(chats.map { chat in
                var chat = chat
                chat.draft = drafts[chat.id] ?? ""
                chat.draftAttachments = attachmentDrafts[chat.id].flatMap { $0.isEmpty ? nil : $0 }
                return chat
            })
            storageError = nil
        } catch {
            storageError = "Chats couldn't be saved. \(error.localizedDescription)"
        }
    }
}
