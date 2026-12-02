import AppKit
import PDFKit

/// A file attached to a message, sent to the model as text. Its copy lives next to the
/// chats file; the chat keeps only this reference.
struct Attachment: Codable, Equatable, Hashable, Identifiable, Sendable {
    let id: UUID
    let name: String

    init(id: UUID = UUID(), name: String) {
        self.id = id
        self.name = name
    }

    static let maxSize = 2 * 1024 * 1024

    /// Documents macOS can read as text, by file extension.
    private static let documentTypes: [String: NSAttributedString.DocumentType] = [
        "docx": .officeOpenXML, "doc": .docFormat, "rtf": .rtf, "odt": .openDocument,
    ]

    /// The file's text: a plain text file, a Word, RTF or OpenDocument text document, or a
    /// PDF with text in it (not a scan), up to `maxSize`.
    static func text(of data: Data, name: String) throws(AttachmentError) -> String {
        guard data.count <= maxSize else { throw .tooLarge(name) }
        let fileExtension = (name as NSString).pathExtension.lowercased()
        if let type = documentTypes[fileExtension] {
            return try documentText(try? NSAttributedString(data: data, options: [.documentType: type], documentAttributes: nil).string, name: name)
        }
        if fileExtension == "pdf" {
            return try documentText(PDFDocument(data: data)?.string, name: name)
        }
        guard !data.contains(0), let text = String(data: data, encoding: .utf8) else { throw .notText(name) }
        return text
    }

    /// A document's text. One with nothing to read, like a scanned PDF, would tell the model nothing.
    private static func documentText(_ text: String?, name: String) throws(AttachmentError) -> String {
        guard let text else { throw .notText(name) }
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw .noText(name) }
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
    case notText(String), noText(String), tooLarge(String), missing(String)

    var errorDescription: String? {
        switch self {
        case .notText(let name): "\u{201C}\(name)\u{201D} can't be read. You can attach text files, Word, RTF and OpenDocument text documents, and PDFs."
        case .noText(let name): "\u{201C}\(name)\u{201D} has no text to read, like a scanned PDF."
        case .tooLarge(let name): "\u{201C}\(name)\u{201D} is too large. Files can be up to \(Attachment.maxSize / 1024 / 1024) MB."
        case .missing(let name): "\u{201C}\(name)\u{201D} is no longer there."
        }
    }
}
