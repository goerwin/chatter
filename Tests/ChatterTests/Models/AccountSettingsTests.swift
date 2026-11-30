import AppKit
import SwiftUI
import XCTest
@testable import Chatter

@MainActor
final class AccountSettingsTests: XCTestCase {
    private var file: URL!
    private let secrets = InMemorySecretStore()

    override func setUp() async throws {
        file = FileManager.default.temporaryDirectory.appending(path: "\(UUID())/config.json")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    func testAddingAGatewayAccountSavesItAndItsKey() async throws {
        let settings = SettingsStore(fileURL: file)
        var added: String?
        let window = makeWindow(AddAccountSheet(settings: settings, secrets: secrets) { added = $0 })
        defer { window.close() }
        await settle(window)
        let content = try XCTUnwrap(window.contentView)

        try await type("GoCode", into: field("Work", in: content), in: window)
        try await type("https://gateway.example.com/", into: field("https://api.anthropic.com", in: content), in: window)
        try await type("sk-gateway", into: field("Required", in: content), in: window)
        window.makeFirstResponder(nil)
        await pressKey("\r", code: 36, in: window)
        await settle(window)

        XCTAssertEqual(added, "gocode")
        XCTAssertEqual(settings.config.accounts, [
            Account(id: "gocode", name: "GoCode", kind: .anthropic, baseURL: URL(string: "https://gateway.example.com")),
        ])
        XCTAssertEqual(secrets.values["account:gocode"], "sk-gateway", "The key goes to the Keychain")
        XCTAssertFalse(try String(contentsOf: file, encoding: .utf8).contains("sk-gateway"), "Never in the settings file")
    }

    func testDeletingAnAccountRemovesItsModelsAndKey() throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"""
        {
          "accounts": [{ "id": "work", "name": "Work", "type": "openai" }],
          "models": [{ "source": "claudeCode", "id": "opus" }, { "source": "work", "id": "gpt-5.5" }],
          "defaultModel": "work:gpt-5.5"
        }
        """#.utf8).write(to: file)
        let settings = SettingsStore(fileURL: file)
        let account = try XCTUnwrap(settings.config.accounts.first)
        secrets.values[account.secretName] = "sk-test"

        try settings.deleteAccount(account, secrets: secrets)

        XCTAssertEqual(settings.config.accounts, [])
        XCTAssertEqual(settings.config.models.map(\.key), ["claudeCode:opus"])
        XCTAssertNil(settings.config.defaultModel)
        XCTAssertNil(secrets.values[account.secretName])
    }

    func testNewAccountIDsComeFromTheirNames() {
        XCTAssertEqual(Account.makeID(from: "GoCode", taken: []), "gocode")
        XCTAssertEqual(Account.makeID(from: "My Work (EU)", taken: []), "my-work-eu")
        XCTAssertEqual(Account.makeID(from: "Work", taken: ["work", "work-2"]), "work-3")
        XCTAssertEqual(Account.makeID(from: "!!!", taken: []), "account")
    }

    private func makeWindow(_ view: some View) -> NSWindow {
        _ = NSApplication.shared
        let window = NSWindow(
            contentRect: NSRect(x: -10000, y: -10000, width: 460, height: 420),
            styleMask: [.titled, .resizable, .closable], backing: .buffered, defer: false
        )
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: view)
        window.makeKeyAndOrderFront(nil)
        return window
    }

    /// A text field, by the hint it shows while empty.
    private func field(_ placeholder: String, in view: NSView) throws -> NSTextField {
        try XCTUnwrap(
            descendants(of: NSTextField.self, in: view).first { $0.isEditable && $0.placeholderString ?? $0.placeholderAttributedString?.string == placeholder },
            "No \"\(placeholder)\" field"
        )
    }

    private func type(_ text: String, into field: NSTextField, in window: NSWindow) async throws {
        window.makeFirstResponder(field)
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView)
        editor.insertText(text, replacementRange: editor.selectedRange())
        await settle(window, seconds: 0.05)
    }
}
