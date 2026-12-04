import AppKit
import XCTest
@testable import Chatter

@MainActor
final class MenuShortcutTests: XCTestCase {
    private final class Target: NSObject {
        var runs: [String] = []
        @objc func run(_ sender: NSMenuItem) { runs.append(sender.title) }
    }

    /// A main menu like the app's: Hide Chatter on Cmd+H, then the Chat menu with its defaults.
    private func installMenu(_ target: Target) -> () -> Void {
        _ = NSApplication.shared
        func item(_ title: String, _ key: String, _ modifiers: NSEvent.ModifierFlags) -> NSMenuItem {
            let item = NSMenuItem(title: title, action: #selector(Target.run(_:)), keyEquivalent: key)
            item.keyEquivalentModifierMask = modifiers
            item.target = target
            return item
        }
        let menu = NSMenu()
        for (title, items) in [("Chatter", [item("Hide Chatter", "h", .command)]),
                               ("Chat", [item("Previous Chat", "h", .option), item("Next Chat", "l", .option)])] {
            let top = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            top.submenu = NSMenu(title: title)
            items.forEach { top.submenu?.addItem($0) }
            menu.addItem(top)
        }
        let previousMenu = NSApp.mainMenu
        NSApp.mainMenu = menu
        return { NSApp.mainMenu = previousMenu }
    }

    private func typingWindow() async throws -> (NSWindow, NSTextView) {
        let model = ChatsModel(storage: InMemoryChatStorage(), provider: ScriptedProvider())
        let window = await makeWindow(model: model)
        let input = try composer(in: window)
        window.makeFirstResponder(input)
        input.insertText("Hi", replacementRange: input.selectedRange())
        return (window, input)
    }

    func testOptionShortcutsRunTheirCommandWhileTyping() async throws {
        let target = Target()
        let restore = installMenu(target)
        defer { restore() }
        let monitor = CommandShortcuts.install { Config() }
        defer { NSEvent.removeMonitor(monitor) }
        let (window, input) = try await typingWindow()
        defer { window.close() }

        NSApp.sendEvent(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .option, timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: "¬", charactersIgnoringModifiers: "l", isARepeat: false, keyCode: 37
        )!)
        await settle(window)

        XCTAssertEqual(target.runs, ["Next Chat"])
        XCTAssertEqual(input.string, "Hi")
    }

    func testAKeyYouSetBeatsTheAppsOwnMenus() async throws {
        let target = Target()
        let restore = installMenu(target)
        defer { restore() }
        let config = try Config.parse(Data(#"{ "shortcuts": { "Chat: Previous Chat": "cmd+h" } }"#.utf8))
        let monitor = CommandShortcuts.install { config }
        defer { NSEvent.removeMonitor(monitor) }
        let (window, _) = try await typingWindow()
        defer { window.close() }

        await pressKey("h", code: 4, modifiers: .command, in: window)

        XCTAssertEqual(target.runs, ["Previous Chat"], "Not Hide Chatter")
    }

    func testAnExtraShortcutRunsTheCommand() async throws {
        let target = Target()
        let restore = installMenu(target)
        defer { restore() }
        let config = try Config.parse(Data(#"{ "shortcuts": { "Chat: Next Chat": ["alt+l", "cmd+shift+down", "f3"] } }"#.utf8))
        let monitor = CommandShortcuts.install { config }
        defer { NSEvent.removeMonitor(monitor) }
        let (window, _) = try await typingWindow()
        defer { window.close() }

        await pressKey("\u{F701}", code: 125, modifiers: [.command, .shift], in: window)
        await pressKey("\u{F706}", code: 99, modifiers: .function, in: window)
        XCTAssertEqual(target.runs, ["Next Chat", "Next Chat"])
        await pressKey("\u{F700}", code: 126, modifiers: [.command, .shift], in: window)
        XCTAssertEqual(target.runs.count, 2, "Other keys go to the text as usual")
    }

    func testTabAndShiftTabMoveBetweenAreasLikeANormalTextField() async throws {
        var chat = Chat()
        chat.messages = [ChatMessage(role: .user, content: "Hi")]
        let model = ChatsModel(storage: InMemoryChatStorage([chat]), provider: ScriptedProvider())
        model.selectedChatID = chat.id
        let window = await makeWindow(model: model)
        defer { window.close() }
        let monitor = FocusCycle.installTabKeys()
        defer { NSEvent.removeMonitor(monitor) }
        let input = try composer(in: window)
        window.makeFirstResponder(input)
        input.insertText("Draft", replacementRange: input.selectedRange())

        await pressKey("\t", code: 48, in: window)
        XCTAssertEqual((window.firstResponder as? NSView)?.identifier, ModelPicker.identifier)
        XCTAssertEqual(input.string, "Draft", "Tab doesn't type into the message")
        await pressKey("\t", code: 48, in: window)
        XCTAssertEqual((window.firstResponder as? NSView)?.identifier, MessageKeyboard.identifier)
        // The message's Copy button, then out to the chat list.
        await pressKey("\t", code: 48, in: window)
        XCTAssertEqual((window.firstResponder as? NSView)?.identifier, MessageKeyboard.identifier)
        await pressKey("\t", code: 48, in: window)
        XCTAssertTrue(window.firstResponder is NSTableView)
        await pressKey("\t", code: 48, in: window)
        XCTAssertTrue(window.firstResponder === input, "Tab wraps around to the message box")
        await pressKey("\u{19}", code: 48, modifiers: .shift, in: window)
        await pressKey("\u{19}", code: 48, modifiers: .shift, in: window)
        await pressKey("\u{19}", code: 48, modifiers: .shift, in: window)
        await pressKey("\u{19}", code: 48, modifiers: .shift, in: window)
        XCTAssertTrue(window.firstResponder === input)
        await pressKey("\u{19}", code: 48, modifiers: .shift, in: window)
        XCTAssertTrue(window.firstResponder is NSTableView, "Shift+Tab wraps around to the chat list")
    }
}
