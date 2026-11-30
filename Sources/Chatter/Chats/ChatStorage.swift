import Foundation

@MainActor
protocol ChatStorage {
    func load() throws -> [Chat]
    func save(_ chats: [Chat]) throws
}

/// Saves all chats to one private JSON file.
struct FileChatStorage: ChatStorage {
    let fileURL: URL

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
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true,
            attributes: [.posixPermissions: 0o700]
        )
        try JSONEncoder().encode(chats).write(to: fileURL, options: .atomic)
        try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: fileURL.path)
    }
}
