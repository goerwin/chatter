import Foundation

/// A running `codex app-server`: Codex's JSON-RPC protocol over standard input and output, one
/// JSON message per line. It runs with Codex's plugins, apps, browser and computer use off.
@MainActor
final class CodexAppServer {
    typealias Notification = (method: String, params: [String: Any])

    private let tool: RunningTool
    private var notifications: [Notification] = []
    private var nextID = 1

    init(executableURL: URL) throws {
        // Unknown names in `-c` only warn, so these keep working as Codex adds and removes features.
        tool = try RunningTool(executableURL, arguments: ["app-server"] + ["plugins", "apps", "browser_use", "computer_use", "image_generation"]
            .flatMap { ["-c", "features.\($0)=false"] })
    }

    /// Ends Codex and removes its log.
    func close() {
        tool.close()
    }

    /// Introduces Chatter, as Codex expects before anything else.
    func initialize() async throws {
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
        _ = try await request("initialize", ["clientInfo": ["name": "chatter", "title": "Chatter", "version": version]])
        try send(["method": "initialized"])
    }

    /// Sends a request and waits for its result. Notifications that arrive meanwhile wait for
    /// `nextNotification()`.
    func request(_ method: String, _ params: [String: Any] = [:]) async throws -> [String: Any] {
        let id = nextID
        nextID += 1
        try send(["id": id, "method": method, "params": params])
        while let message = try await nextMessage() {
            if let notification = Self.notification(in: message) {
                notifications.append(notification)
            } else if message["id"] as? Int == id {
                if let error = message["error"] as? [String: Any] {
                    throw ChatGenerationError.failed("Codex couldn't answer: \(error["message"] as? String ?? method)")
                }
                return message["result"] as? [String: Any] ?? [:]
            }
        }
        throw stopped()
    }

    /// The next notification, or nil once Codex quits.
    func nextNotification() async throws -> Notification? {
        if !notifications.isEmpty { return notifications.removeFirst() }
        while let message = try await nextMessage() {
            if let notification = Self.notification(in: message) { return notification }
        }
        return nil
    }

    /// Why Codex quit early, with the last line it logged.
    func stopped() -> ChatGenerationError {
        let last = tool.errorOutput.split(whereSeparator: \.isNewline).last { !$0.contains("ignoring") && !$0.contains("is ignored") }
        return .failed(last.map { "Codex stopped: \($0)" } ?? "Codex stopped before it answered. Retry.")
    }

    nonisolated func terminate() {
        tool.terminate()
    }

    private func send(_ message: [String: Any]) throws {
        var data = try JSONSerialization.data(withJSONObject: message, options: .withoutEscapingSlashes)
        data.append(0x0A)
        tool.write(data)
    }

    /// The next message from Codex. Its own requests get an error, since a plain chat has
    /// nothing to approve or answer.
    private func nextMessage() async throws -> [String: Any]? {
        while let line = try await tool.nextLine() {
            guard let message = try? JSONSerialization.jsonObject(with: line) as? [String: Any] else { continue }
            if let id = message["id"], message["method"] != nil {
                try send(["id": id, "error": ["code": -32601, "message": "Chatter doesn't support this request."]])
                continue
            }
            return message
        }
        return nil
    }

    private static func notification(in message: [String: Any]) -> Notification? {
        guard message["id"] == nil, let method = message["method"] as? String else { return nil }
        return (method, message["params"] as? [String: Any] ?? [:])
    }
}
