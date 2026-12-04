import AppKit
import XCTest
@testable import Chatter

@MainActor
final class MenuShortcutTests: XCTestCase {
    private final class Target: NSObject {
        var count = 0
        @objc func run(_ sender: Any?) { count += 1 }
    }

    func testOptionShortcutsRunTheirCommandWhileTyping() async throws {
        let target = Target()
        let menu = NSMenu()
        let chat = NSMenuItem(title: "Chat", action: nil, keyEquivalent: "")
        chat.submenu = NSMenu(title: "Chat")
        let next = NSMenuItem(title: "Next Chat", action: #selector(Target.run(_:)), keyEquivalent: "l")
        next.keyEquivalentModifierMask = .option
        next.target = target
        chat.submenu?.addItem(next)
        menu.addItem(chat)
        let previousMenu = NSApp.mainMenu
        NSApp.mainMenu = menu
        defer { NSApp.mainMenu = previousMenu }
        let monitor = MenuShortcutPriority.install()
        defer { NSEvent.removeMonitor(monitor) }

        let model = ChatsModel(storage: InMemoryChatStorage(), provider: ScriptedProvider())
        let window = await makeWindow(model: model)
        defer { window.close() }
        let input = try composer(in: window)
        window.makeFirstResponder(input)
        input.insertText("Hi", replacementRange: input.selectedRange())

        NSApp.sendEvent(NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: .option, timestamp: 0, windowNumber: window.windowNumber,
            context: nil, characters: "¬", charactersIgnoringModifiers: "l", isARepeat: false, keyCode: 37
        )!)
        await settle(window)

        XCTAssertEqual(target.count, 1)
        XCTAssertEqual(input.string, "Hi")
    }

    func testAnExtraShortcutPressesTheCommandsMenuItem() async throws {
        _ = NSApplication.shared
        let target = Target()
        let menu = NSMenu()
        let chat = NSMenuItem(title: "Chat", action: nil, keyEquivalent: "")
        chat.submenu = NSMenu(title: "Chat")
        let next = NSMenuItem(title: "Next Chat", action: #selector(Target.run(_:)), keyEquivalent: "l")
        next.keyEquivalentModifierMask = .option
        next.target = target
        chat.submenu?.addItem(next)
        // The first item is the app menu, as in the app.
        menu.addItem(NSMenuItem(title: "Chatter", action: nil, keyEquivalent: ""))
        menu.addItem(chat)
        let previousMenu = NSApp.mainMenu
        NSApp.mainMenu = menu
        defer { NSApp.mainMenu = previousMenu }
        let config = try Config.parse(Data(#"{ "shortcuts": { "Chat: Next Chat": ["alt+l", "cmd+shift+down"] } }"#.utf8))
        let monitor = ExtraShortcuts.install { config }
        defer { NSEvent.removeMonitor(monitor) }

        let model = ChatsModel(storage: InMemoryChatStorage(), provider: ScriptedProvider())
        let window = await makeWindow(model: model)
        defer { window.close() }
        let input = try composer(in: window)
        window.makeFirstResponder(input)
        input.insertText("Hi", replacementRange: input.selectedRange())

        await pressKey("\u{F701}", code: 125, modifiers: [.command, .shift], in: window)
        XCTAssertEqual(target.count, 1)
        await pressKey("\u{F700}", code: 126, modifiers: [.command, .shift], in: window)
        XCTAssertEqual(target.count, 1, "Other keys go to the text as usual")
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
