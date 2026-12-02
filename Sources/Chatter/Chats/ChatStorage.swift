import Foundation

@MainActor
protocol ChatStorage {
    func load() throws -> [Chat]
    func save(_ chats: [Chat]) throws
    /// Keeps a copy of a text file, for a message to point to.
    func addAttachment(_ file: URL) throws -> Attachment
    func text(of attachment: Attachment) throws -> String
    /// The kept copy, to show in Finder. Nil if it's not a file on disk.
    func fileURL(of attachment: Attachment) -> URL?
    /// Deletes the attached files that aren't in `keep`.
    func removeAttachments(except keep: Set<Attachment.ID>)
}

/// Saves all chats to one private JSON file, and attached files in a folder next to it.
struct FileChatStorage: ChatStorage {
    let fileURL: URL
    private var attachmentsURL: URL { fileURL.deletingLastPathComponent().appending(path: "attachments") }

    /// `CHATTER_CHATS_PATH` points at another file, to try the app with sample chats.
    static let `default` = FileChatStorage(fileURL: {
        if let path = ProcessInfo.processInfo.environment["CHATTER_CHATS_PATH"], !path.isEmpty {
            return URL(fileURLWithPath: path)
        }
        return URL.applicationSupportDirectory.appending(path: "Chatter/chats.json")
    }())

    func load() throws -> [Chat] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        return try JSONDecoder().decode([Chat].self, from: Data(contentsOf: fileURL))
    }

    func save(_ chats: [Chat]) throws {
        try Self.createPrivateDirectory(fileURL.deletingLastPathComponent())
        try JSONEncoder().encode(chats).write(to: fileURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }

    func addAttachment(_ file: URL) throws -> Attachment {
        let name = file.lastPathComponent
        let data = try Data(contentsOf: file)
        _ = try Attachment.text(of: data, name: name)
        let attachment = Attachment(name: name)
        let folder = attachmentsURL.appending(path: attachment.id.uuidString)
        try Self.createPrivateDirectory(folder)
        try data.write(to: folder.appending(path: name), options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: folder.appending(path: name).path)
        return attachment
    }

    func fileURL(of attachment: Attachment) -> URL? {
        let url = attachmentsURL.appending(path: attachment.id.uuidString).appending(path: attachment.name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    func text(of attachment: Attachment) throws -> String {
        guard let url = fileURL(of: attachment), let data = FileManager.default.contents(atPath: url.path) else { throw AttachmentError.missing(attachment.name) }
        return try Attachment.text(of: data, name: attachment.name)
    }

    func removeAttachments(except keep: Set<Attachment.ID>) {
        let folders = (try? FileManager.default.contentsOfDirectory(at: attachmentsURL, includingPropertiesForKeys: nil)) ?? []
        for folder in folders where UUID(uuidString: folder.lastPathComponent).map({ !keep.contains($0) }) ?? false {
            try? FileManager.default.removeItem(at: folder)
        }
    }

    private static func createPrivateDirectory(_ url: URL) throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
    }
}
