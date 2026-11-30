import AppKit

/// `Chatter send`: sends a message to Chatter from the command line.
/// It hands the message to the app as a small file that macOS opens with Chatter, which
/// starts Chatter if needed.
enum SendCommand {
    static let usage = """
    Usage: Chatter send [--chat NAME] [--instructions TEXT] [--replace] [--model MODEL] [--effort LEVEL] MESSAGE

      --chat NAME           Send to the chat with this name, or a new chat with it.
      --instructions TEXT   Instructions for every message in a new or replaced chat.
      --replace             Clear the named chat's messages and instructions first.
      --model MODEL         A model from Settings › Models, by name, ID or "source:id".
                            Default, or when it isn't available on this Mac:
                            Settings' default model, then the one you used last.
      --effort LEVEL        low, medium, high, xhigh or max (Claude and OpenAI).
                            Default: Settings' default effort.
      MESSAGE               The message to send. Use - to read it from standard input.
    """

    enum Failure: LocalizedError, Equatable {
        case usage(String)
        case notDelivered(String)

        var errorDescription: String? {
            switch self {
            case .usage(let problem): "\(problem)\n\n\(SendCommand.usage)"
            case .notDelivered(let reason): "Chatter couldn't receive the message. \(reason)"
            }
        }
    }

    /// - Parameters:
    ///   - models: the models you can use on this Mac, which `--model` picks from.
    ///   - warn: tells you a `--model` isn't available, so the default is used instead.
    static func parse(
        _ arguments: [String], models: [ModelEntry] = [], warn: (String) -> Void = { _ in }, standardInput: () -> String
    ) throws(Failure) -> ChatRequest {
        var chat: String?
        var modelName: String?
        var effortName: String?
        var instructions: String?
        var replace = false
        var message: String?
        var remaining = arguments[...]
        func value(for option: String) throws(Failure) -> String {
            guard let value = remaining.popFirst() else { throw .usage("\(option) needs a value.") }
            return value
        }
        while let argument = remaining.popFirst() {
            switch argument {
            case "--chat": chat = try value(for: argument)
            case "--instructions": instructions = try value(for: argument)
            case "--replace": replace = true
            case "--model": modelName = try value(for: argument)
            case "--effort": effortName = try value(for: argument)
            case "--": message = remaining.joined(separator: " "); remaining = []
            case let option where option.hasPrefix("--"): throw .usage("Unknown option \(option).")
            default:
                guard message == nil else { throw .usage("Pass the message as one argument (quote it).") }
                message = argument == "-" ? standardInput() : argument
            }
        }
        guard let message, !message.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw .usage("The message is empty.")
        }
        if replace, chat == nil { throw .usage("--replace needs --chat.") }
        let entry = try modelName.flatMap { name throws(Failure) in try model(named: name, in: models, warn: warn) }
        let effort = try effortName.map { name throws(Failure) -> Effort in
            guard let effort = Effort(rawValue: name) else {
                throw .usage("--effort must be one of \(Effort.allCases.map(\.rawValue).joined(separator: ", ")).")
            }
            if let entry, !entry.source.supportsEffort { throw .usage("\(entry.name) doesn't take an effort level.") }
            return effort
        }
        let name = chat?.trimmingCharacters(in: .whitespacesAndNewlines)
        let trimmedInstructions = instructions?.trimmingCharacters(in: .whitespacesAndNewlines)
        return ChatRequest(
            message: message,
            chat: name?.isEmpty == false ? name : nil,
            instructions: trimmedInstructions?.isEmpty == false ? trimmedInstructions : nil,
            replace: replace,
            model: entry == nil && effort == nil ? nil : ModelSelection(key: entry?.key, effort: effort)
        )
    }

    /// A model by its "source:id" key, ID or name, ignoring case. Nil, with a warning, when there's none.
    private static func model(named name: String, in models: [ModelEntry], warn: (String) -> Void) throws(Failure) -> ModelEntry? {
        let matches = models.filter { $0.key == name }.isEmpty
            ? models.filter { $0.id.caseInsensitiveCompare(name) == .orderedSame || $0.name.caseInsensitiveCompare(name) == .orderedSame }
            : models.filter { $0.key == name }
        let available = models.map(\.key).joined(separator: ", ")
        switch matches.count {
        case 1: return matches[0]
        case 0:
            warn("\"\(name)\" isn't available on this Mac, so Chatter uses the default model. " + (models.isEmpty ? "Add models in Settings › Models." : "Models: \(available)."))
            return nil
        default: throw .usage("\"\(name)\" matches several models. Use one of: \(matches.map(\.key).joined(separator: ", ")).")
        }
    }

    /// Runs `Chatter send …` and exits.
    static func run(_ arguments: [String]) -> Never {
        if arguments.contains("--help") || arguments.contains("-h") {
            print(usage)
            exit(EXIT_SUCCESS)
        }
        do {
            let settings = (try? Data(contentsOf: SettingsStore.defaultFileURL)).flatMap { try? Config.parse($0) } ?? Config()
            let models = MainActor.assumeIsolated { MachineSettings().models(in: settings) }
            let request = try parse(arguments, models: models, warn: { warning in
                FileHandle.standardError.write(Data("chatter: \(warning)\n".utf8))
            }) {
                String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
            }
            try deliver(request, to: Bundle.main.bundleURL)
            exit(EXIT_SUCCESS)
        } catch {
            FileHandle.standardError.write(Data("chatter: \(error.localizedDescription)\n".utf8))
            exit(EXIT_FAILURE)
        }
    }

    private static func deliver(_ request: ChatRequest, to app: URL) throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("Chatter Requests", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent(UUID().uuidString).appendingPathExtension(RequestInbox.fileExtension)
        try JSONEncoder().encode(request).write(to: file, options: .atomic)
        let done = DispatchSemaphore(value: 0)
        nonisolated(unsafe) var failure: Error?
        NSWorkspace.shared.open([file], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration()) { _, error in
            failure = error
            done.signal()
        }
        done.wait()
        if let failure {
            try? FileManager.default.removeItem(at: file)
            throw Failure.notDelivered(failure.localizedDescription)
        }
    }
}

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

final class AppDelegate: NSObject, NSApplicationDelegate {
    func application(_ application: NSApplication, open urls: [URL]) {
        RequestInbox.open(urls)
    }
}
