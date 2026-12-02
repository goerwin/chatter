import Foundation

/// A running `codex app-server`: Codex's JSON-RPC protocol over standard input and output, one
/// JSON message per line. It runs with Codex's plugins, apps, browser and computer use off.
@MainActor
final class CodexAppServer {
    typealias Notification = (method: String, params: [String: Any])

    private nonisolated let process = Process()
    private let input = Pipe()
    private let errorLog: URL
    private var lines: AsyncLineSequence<FileHandle.AsyncBytes>.AsyncIterator
    private var notifications: [Notification] = []
    private var nextID = 1

    init(executableURL: URL) throws {
        errorLog = FileManager.default.temporaryDirectory.appending(path: "chatter-codex-\(UUID().uuidString).log")
        FileManager.default.createFile(atPath: errorLog.path, contents: nil)
        let output = Pipe()
        process.executableURL = executableURL
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        // Unknown names in `-c` only warn, so these keep working as Codex adds and removes features.
        process.arguments = ["app-server"] + ["plugins", "apps", "browser_use", "computer_use", "image_generation"]
            .flatMap { ["-c", "features.\($0)=false"] }
        process.environment = CommandLineTool.environment
        process.standardInput = input
        process.standardOutput = output
        // A file, not a pipe: a full pipe would stall Codex while nothing reads it.
        process.standardError = try FileHandle(forWritingTo: errorLog)
        lines = output.fileHandleForReading.bytes.lines.makeAsyncIterator()
        try process.run()
    }

    /// Ends Codex and removes its log.
    func close() {
        terminate()
        try? FileManager.default.removeItem(at: errorLog)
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
        let log = (try? String(contentsOf: errorLog, encoding: .utf8)) ?? ""
        let last = log.split(whereSeparator: \.isNewline).last { !$0.contains("ignoring") && !$0.contains("is ignored") }
        return .failed(last.map { "Codex stopped: \($0)" } ?? "Codex stopped before it answered. Retry.")
    }

    nonisolated func terminate() {
        if process.isRunning { process.terminate() }
    }

    private func send(_ message: [String: Any]) throws {
        var data = try JSONSerialization.data(withJSONObject: message, options: .withoutEscapingSlashes)
        data.append(0x0A)
        try input.fileHandleForWriting.write(contentsOf: data)
    }

    /// The next message from Codex. Its own requests get an error, since a plain chat has
    /// nothing to approve or answer.
    private func nextMessage() async throws -> [String: Any]? {
        var lines = self.lines
        defer { self.lines = lines }
        while let line = try await lines.next() {
            guard let message = try? JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any] else { continue }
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
