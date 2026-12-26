import Foundation

/// A command-line tool that's running, like `claude` or `codex`: write to its standard input and
/// read its standard output line by line. Nothing here blocks a thread while the tool is busy,
/// unlike `FileHandle.write`, `FileHandle.bytes` (one shared reader for the whole app) and
/// `Process.waitUntilExit`.
@MainActor
final class RunningTool {
    private nonisolated let process = Process()
    private let input: DispatchIO
    private let output: DispatchIO
    private let chunks: AsyncStream<Data>
    private let exits: AsyncStream<Int32>
    private let errorLog: URL
    private var unread = Data()

    init(_ executable: URL, arguments: [String]) throws {
        errorLog = FileManager.default.temporaryDirectory.appending(path: "chatter-\(executable.lastPathComponent)-\(UUID().uuidString).log")
        FileManager.default.createFile(atPath: errorLog.path, contents: nil)
        let inputPipe = Pipe(), outputPipe = Pipe()
        process.executableURL = executable
        process.arguments = arguments
        process.currentDirectoryURL = FileManager.default.temporaryDirectory
        process.environment = CommandLineTool.environment
        process.standardInput = inputPipe
        process.standardOutput = outputPipe
        let (exits, exit) = AsyncStream<Int32>.makeStream()
        self.exits = exits
        process.terminationHandler = {
            exit.yield($0.terminationStatus)
            exit.finish()
        }
        do {
            // A file, not a pipe: a full pipe would stall the tool while nothing reads it.
            process.standardError = try FileHandle(forWritingTo: errorLog)
            try process.run()
        } catch {
            try? FileManager.default.removeItem(at: errorLog)
            throw error
        }

        let writer = inputPipe.fileHandleForWriting, reader = outputPipe.fileHandleForReading
        // Writing to a tool that quit fails instead of ending Chatter with SIGPIPE.
        _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
        let queue = DispatchQueue(label: "chatter.running-tool")
        input = DispatchIO(type: .stream, fileDescriptor: writer.fileDescriptor, queue: queue) { @Sendable _ in try? writer.close() }
        output = DispatchIO(type: .stream, fileDescriptor: reader.fileDescriptor, queue: queue) { @Sendable _ in try? reader.close() }
        let (chunks, chunk) = AsyncStream<Data>.makeStream()
        self.chunks = chunks
        // Hands over whatever has arrived, however little.
        output.setLimit(lowWater: 1)
        output.read(offset: 0, length: .max, queue: queue) { @Sendable done, data, _ in
            if let data, !data.isEmpty { chunk.yield(Data(data)) }
            if done { chunk.finish() }
        }
    }

    /// Sends data in the background. If the tool quits before reading it, its output and exit
    /// status say why.
    func write(_ data: Data) {
        let data = data.withUnsafeBytes { DispatchData(bytes: $0) }
        input.write(offset: 0, data: data, queue: .global()) { @Sendable _, _, _ in }
    }

    /// Ends the tool's input once everything written so far is sent.
    func closeInput() {
        input.close()
    }

    /// The next line of output, or nil at its end.
    func nextLine() async throws -> Data? {
        while true {
            if let newline = unread.firstIndex(of: 0x0A) {
                defer { unread = Data(unread[(newline + 1)...]) }
                return unread[..<newline]
            }
            var iterator = chunks.makeAsyncIterator()
            guard let chunk = await iterator.next() else {
                try Task.checkCancellation()
                defer { unread = Data() }
                return unread.isEmpty ? nil : unread
            }
            unread.append(chunk)
        }
    }

    /// Waits for the tool to quit. Call it once.
    func exitStatus() async throws -> Int32? {
        var iterator = exits.makeAsyncIterator()
        let status = await iterator.next()
        try Task.checkCancellation()
        return status
    }

    /// What it has written to standard error.
    var errorOutput: String {
        (try? Data(contentsOf: errorLog)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    nonisolated func terminate() {
        if process.isRunning { process.terminate() }
    }

    /// Ends the tool and removes its log.
    func close() {
        terminate()
        input.close(flags: .stop)
        output.close(flags: .stop)
        try? FileManager.default.removeItem(at: errorLog)
    }
}
