import Foundation

/// Receives `Chatter send` messages: macOS opens their files with Chatter.
@MainActor
enum RequestInbox {
    nonisolated static let fileExtension = "chatterrequest"
    /// Set once the app is ready. Messages that arrive earlier wait for it.
    static var onRequest: ((ChatRequest) -> Void)? {
        didSet { if let onRequest { pending.forEach(onRequest); pending = [] } }
    }
    private static var pending: [ChatRequest] = []

    static func open(_ urls: [URL]) {
        for url in urls where url.pathExtension == fileExtension {
            defer { try? FileManager.default.removeItem(at: url) }
            guard let data = try? Data(contentsOf: url), let request = try? JSONDecoder().decode(ChatRequest.self, from: data) else { continue }
            if let onRequest { onRequest(request) } else { pending.append(request) }
        }
    }
}
