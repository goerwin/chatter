import AppKit
import SwiftUI
import XCTest
@testable import Chatter

/// A provider whose reply the test streams step by step.
@MainActor
final class ScriptedProvider: AIProvider {
    private(set) var requests: [[ChatMessage]] = []
    var failure: (any Error)?
    private var continuation: AsyncThrowingStream<String, any Error>.Continuation?

    func generate(messages: [ChatMessage], onUpdate: @MainActor (String) -> Void) async throws {
        requests.append(messages)
        if let failure { throw failure }
        let (stream, continuation) = AsyncThrowingStream<String, any Error>.makeStream()
        self.continuation = continuation
        for try await text in stream { onUpdate(text) }
        try Task.checkCancellation()
    }

    func update(_ text: String) { continuation?.yield(text) }
    func finish(_ text: String) { continuation?.yield(text); continuation?.finish() }
}

@MainActor
final class InMemoryChatStorage: ChatStorage {
    var chats: [Chat]
    var loadError: (any Error)?
    private(set) var saveCount = 0

    init(_ chats: [Chat] = []) { self.chats = chats }

    func load() throws -> [Chat] {
        if let loadError { throw loadError }
        return chats
    }

    func save(_ chats: [Chat]) throws {
        self.chats = chats
        saveCount += 1
    }

    /// Attached files' text, by attachment.
    var attachments: [Attachment.ID: String] = [:]

    func addAttachment(_ file: URL) throws -> Attachment {
        let attachment = Attachment(name: file.lastPathComponent)
        attachments[attachment.id] = try Attachment.text(of: Data(contentsOf: file), name: attachment.name)
        return attachment
    }

    func text(of attachment: Attachment) throws -> String {
        guard let text = attachments[attachment.id] else { throw AttachmentError.missing(attachment.name) }
        return text
    }

    func fileURL(of attachment: Attachment) -> URL? { nil }

    func removeAttachments(except keep: Set<Attachment.ID>) {
        attachments = attachments.filter { keep.contains($0.key) }
    }
}

/// Writes a file to a new temporary folder, like one you'd pick to attach.
func temporaryFile(_ name: String, contents: Data) throws -> URL {
    let folder = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    let url = folder.appending(path: name)
    try contents.write(to: url)
    return url
}

@MainActor
func waitUntil(timeout: TimeInterval = 2, until condition: () -> Bool) async {
    let deadline = Date(timeIntervalSinceNow: timeout)
    while !condition(), Date() < deadline {
        try? await Task.sleep(for: .milliseconds(10))
    }
    XCTAssertTrue(condition(), "Timed out waiting for condition")
}

/// More than a pipe holds, like a chat with a big attachment.
let longMessage = ChatMessage(role: .user, content: String(repeating: "a", count: 1_000_000))

/// The longest time the main thread was stuck while `work` ran.
@MainActor
func longestFreeze(during work: () async throws -> Void) async throws -> Duration {
    let clock = ContinuousClock()
    var last = clock.now, longest = Duration.zero
    let ticks = Task {
        while !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(10))
            longest = max(longest, clock.now - last)
            last = clock.now
        }
    }
    defer { ticks.cancel() }
    try await work()
    return max(longest, clock.now - last)
}

/// Shows the app's main view in an off-screen window.
@MainActor
func makeWindow(
    model: ChatsModel,
    settings: SettingsStore = SettingsStore(fileURL: FileManager.default.temporaryDirectory.appending(path: "\(UUID())/config.json")),
    pasteboard: NSPasteboard = NSPasteboard(name: .init("chatter-tests-\(UUID())"))
) async -> NSWindow {
    _ = NSApplication.shared
    let window = NSWindow(
        contentRect: NSRect(x: -10000, y: -10000, width: 900, height: 600),
        styleMask: [.titled, .resizable, .closable], backing: .buffered, defer: false
    )
    window.isReleasedWhenClosed = false
    window.contentView = NSHostingView(rootView: ChatsView(
        model: model, settings: settings
    ).environment(\.pasteboard, pasteboard))
    window.makeKeyAndOrderFront(nil)
    await settle(window)
    return window
}

/// Lets pending updates, layout, and drawing run.
@MainActor
func settle(_ window: NSWindow, seconds: TimeInterval = 0.15) async {
    let deadline = Date(timeIntervalSinceNow: seconds)
    while Date() < deadline {
        try? await Task.sleep(for: .milliseconds(10))
        window.contentView?.layoutSubtreeIfNeeded()
        window.displayIfNeeded()
    }
}

@MainActor
func descendants<T: NSView>(of type: T.Type, in view: NSView) -> [T] {
    (view as? T).map { [$0] } ?? view.subviews.flatMap { descendants(of: type, in: $0) }
}

@MainActor
func composer(in window: NSWindow) throws -> NSTextView {
    try XCTUnwrap(descendants(of: NSTextView.self, in: window.contentView!).first { $0.accessibilityLabel() == "Message" })
}

/// Types into the composer and presses Return (with `modifiers`), like a user would.
@MainActor
func type(_ text: String, andSendIn window: NSWindow, modifiers: NSEvent.ModifierFlags = []) async throws {
    let input = try composer(in: window)
    window.makeFirstResponder(input)
    input.insertText(text, replacementRange: input.selectedRange())
    await settle(window, seconds: 0.05)
    let event = NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber,
        context: nil, characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36
    )!
    window.sendEvent(event)
    await settle(window)
}

@MainActor
func pressKey(_ characters: String, code: UInt16, modifiers: NSEvent.ModifierFlags = [], in window: NSWindow) async {
    NSApp.sendEvent(NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: window.windowNumber,
        context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code
    )!)
    await settle(window, seconds: 0.05)
}
