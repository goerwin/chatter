import Foundation

/// A text file attached to a message. Its copy lives next to the chats file; the chat
/// keeps only this reference.
struct Attachment: Codable, Equatable, Hashable, Identifiable, Sendable {
    let id: UUID
    let name: String

    init(id: UUID = UUID(), name: String) {
        self.id = id
        self.name = name
    }

    /// Bigger files would fill most models' context.
    static let maxSize = 512 * 1024

    /// The file's text, if it's a text file that isn't too big.
    static func text(of data: Data, name: String) throws(AttachmentError) -> String {
        guard data.count <= maxSize else { throw .tooLarge(name) }
        guard !data.contains(0), let text = String(data: data, encoding: .utf8) else { throw .notText(name) }
        return text
    }

    /// What the model reads for a message: each file's text, then the message.
    /// - Parameter files: each file's name and text, or the reason it couldn't be read.
    static func messageText(_ content: String, files: [(name: String, text: Result<String, any Error>)]) -> String {
        let blocks = files.map { file in
            switch file.text {
            case .success(let text): "<file name=\"\(file.name)\">\n\(text)\n</file>"
            case .failure(let error): "<file name=\"\(file.name)\">\n(This file couldn't be read: \(error.localizedDescription))\n</file>"
            }
        }
        return (blocks + [content]).filter { !$0.isEmpty }.joined(separator: "\n\n")
    }
}

enum AttachmentError: LocalizedError, Equatable {
    case notText(String), tooLarge(String), missing(String)

    var errorDescription: String? {
        switch self {
        case .notText(let name): "\u{201C}\(name)\u{201D} isn't a text file. Only text files can be attached."
        case .tooLarge(let name): "\u{201C}\(name)\u{201D} is too large. Files can be up to \(Attachment.maxSize / 1024) KB."
        case .missing(let name): "\u{201C}\(name)\u{201D} is no longer there."
        }
    }
}
