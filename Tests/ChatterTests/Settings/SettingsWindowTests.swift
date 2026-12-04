import AppKit
import SwiftUI
import XCTest
@testable import Chatter

@MainActor
final class SettingsWindowTests: XCTestCase {
    private var file: URL!

    override func setUp() async throws {
        file = FileManager.default.temporaryDirectory.appending(path: "\(UUID())/config.json")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    private func fileJSON() throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
    }

    func testChangesKeepTheRestOfTheFileAndDefaultsLeaveIt() throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(##"{ "accentColor": "#d9488f" }"##.utf8).write(to: file)
        let store = SettingsStore(fileURL: file)

        try store.change { $0["layout"] = "inset" }
        XCTAssertEqual(store.config.layout, .inset)
        XCTAssertEqual(try fileJSON()["accentColor"] as? String, "#d9488f")

        try store.change { $0["layout"] = nil }
        XCTAssertEqual(store.config.layout, .studio)
        XCTAssertNil(try fileJSON()["layout"])
    }

    func testSettingsEditsLeaveOtherSettingsAsWritten() throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"""
        {
          "accentColor": "#D9488F",
          "models": [{ "source": "claudeCode", "id": "opus" }, { "source": "claudeCode", "id": "haiku", "name": "Haiku" }],
          "shortcuts": { "Chat: Next Chat": "ALT+J" }
        }
        """#.utf8).write(to: file)
        let store = SettingsStore(fileURL: file)

        try store.update { $0.removeModel("claudeCode:opus") }
        try store.update { $0.layout = .inset }

        XCTAssertEqual(store.config.models.map(\.key), ["claudeCode:haiku"])
        XCTAssertEqual(store.config.layout, .inset)
        XCTAssertEqual(try fileJSON()["accentColor"] as? String, "#D9488F")
        XCTAssertEqual(try fileJSON()["shortcuts"] as? [String: String], ["Chat: Next Chat": "ALT+J"])

        try store.update { $0.layout = .studio }
        XCTAssertNil(try fileJSON()["layout"], "A default leaves the file")
    }

    func testAMistakeIsRejectedWithoutTouchingTheFile() throws {
        let store = SettingsStore(fileURL: file)
        try store.change { $0["shortcuts"] = ["Chat: Next Chat": "alt+j"] }
        let before = try Data(contentsOf: file)

        XCTAssertThrowsError(try store.change { $0["shortcuts"] = ["Chat: Next Chat": "alt+j", "Chat: Previous Chat": "alt+j"] }) { error in
            XCTAssertTrue((error as? ConfigError)?.message.contains("set for both") == true)
        }
        XCTAssertEqual(try Data(contentsOf: file), before)
        XCTAssertEqual(store.config.shortcuts(for: .nextChat).first?.text, "alt+j")
    }

    func testKeyPressesBecomeShortcuts() {
        func event(_ characters: String, code: UInt16, _ modifiers: NSEvent.ModifierFlags) -> NSEvent {
            NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0,
                             context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code)!
        }
        XCTAssertEqual(Shortcut(event: event("\r", code: 36, .command))?.text, "cmd+enter")
        XCTAssertEqual(Shortcut(event: event("\t", code: 48, .option))?.text, "alt+tab")
        XCTAssertEqual(Shortcut(event: event("\u{F701}", code: 125, .option))?.text, "alt+down")
        XCTAssertEqual(Shortcut(event: event("\u{F706}", code: 99, .function))?.text, "f3", "Function keys need no modifier")
        XCTAssertEqual(Shortcut(event: event("\u{F707}", code: 118, [.function, .command]))?.symbols, "⌘F4")
        XCTAssertNil(Shortcut(event: event("l", code: 37, [])), "Plain typing can't be a shortcut")
        XCTAssertNil(Shortcut(event: event("L", code: 37, .shift)))
        XCTAssertEqual(Shortcut(key: "\u{F701}", modifiers: [.command, .shift]).symbols, "⇧⌘↓")
    }

    func testRecordingAShortcutInSettingsSavesIt() async throws {
        let store = SettingsStore(fileURL: file)
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 600, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ShortcutsSettingsView(settings: store))
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        await settle(window)
        let nextChat = try XCTUnwrap(window.contentView?.firstDescendant { $0.accessibilityLabel() == "Shortcut ⌥L" }, "Next Chat's shortcut")

        nextChat.mouseDown(with: NSEvent())
        await pressKey("j", code: 38, modifiers: .option, in: window)
        await settle(window)

        XCTAssertEqual(try fileJSON()["shortcuts"] as? [String: String], ["Chat: Next Chat": "alt+j"])
        XCTAssertEqual(nextChat.accessibilityLabel(), "Shortcut ⌥J")
    }

    func testChangingACommandsSecondShortcutKeepsTheFirst() async throws {
        let store = SettingsStore(fileURL: file)
        try store.change { $0["shortcuts"] = ["Chat: Next Chat": ["alt+l", "alt+down"]] }
        _ = NSApplication.shared
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 600, height: 700), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ShortcutsSettingsView(settings: store))
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        await settle(window)
        XCTAssertNotNil(window.contentView?.firstDescendant { $0.accessibilityLabel() == "Shortcut ⌥L" })
        let second = try XCTUnwrap(window.contentView?.firstDescendant { $0.accessibilityLabel() == "Shortcut ⌥↓" })

        second.mouseDown(with: NSEvent())
        await pressKey("j", code: 38, modifiers: .option, in: window)
        await settle(window)

        XCTAssertEqual(try fileJSON()["shortcuts"] as? [String: [String]], ["Chat: Next Chat": ["alt+l", "alt+j"]])
    }

    func testANewShortcutsRecorderRecordsRightAwayAndEscapeCancelsIt() async throws {
        var cancelled = false
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 200, height: 60), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ShortcutRecorder(shortcut: nil, startsRecording: true) { cancelled = true } onRecord: { _ in })
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        await settle(window)
        let recorder = try XCTUnwrap(window.contentView?.firstDescendant { $0 is ShortcutRecorder.RecorderView })
        XCTAssertEqual(recorder.accessibilityLabel(), "Recording shortcut")

        await pressKey("\u{1B}", code: 53, in: window)
        XCTAssertTrue(cancelled)
    }

    func testTheRecorderGetsCommandShortcutsBeforeTheMenus() async throws {
        var recorded: Shortcut?
        let window = NSWindow(contentRect: NSRect(x: -10000, y: -10000, width: 200, height: 60), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: ShortcutRecorder(shortcut: nil) { recorded = $0 })
        window.makeKeyAndOrderFront(nil)
        defer { window.close() }
        await settle(window)
        let recorder = try XCTUnwrap(window.contentView?.firstDescendant { $0 is ShortcutRecorder.RecorderView })
        window.makeFirstResponder(recorder)

        await pressKey("n", code: 45, modifiers: .command, in: window)
        XCTAssertEqual(recorded?.text, "cmd+n")
        XCTAssertFalse(window.firstResponder === recorder, "Recording ends after one shortcut")
    }
}
