import AppKit
import SwiftUI
import XCTest
@testable import Chatter

@MainActor
final class AccountSettingsTests: XCTestCase {
    private var file: URL!
    private let secrets = InMemorySecretStore()
    private var machine: MachineSettings!

    override func setUp() async throws {
        file = FileManager.default.temporaryDirectory.appending(path: "\(UUID())/config.json")
        machine = MachineSettings(defaults: UserDefaults(suiteName: "chatter-tests-\(UUID())")!)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: file.deletingLastPathComponent())
    }

    func testAddingAGatewayAccountSavesItAndItsKey() async throws {
        let settings = SettingsStore(fileURL: file, machine: machine)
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
            Account(id: "gocode", name: "GoCode", kind: .anthropic),
        ])
        XCTAssertEqual(settings.accounts.first?.url.absoluteString, "https://gateway.example.com", "No trailing slash")
        XCTAssertEqual(secrets.values["account:gocode"], "sk-gateway", "The key goes to the Keychain")
        let saved = try String(contentsOf: file, encoding: .utf8)
        XCTAssertFalse(saved.contains("sk-gateway"), "Never in the settings file")
        XCTAssertFalse(saved.contains("gateway.example.com"), "The base URL is for this Mac only")
    }

    func testAnAPIAccountNeedsAKeyToBeAdded() async throws {
        let settings = SettingsStore(fileURL: file, machine: machine)
        let window = makeWindow(AddAccountSheet(settings: settings, secrets: secrets) { _ in })
        defer { window.close() }
        await settle(window)
        try await type("Work", into: field("Work", in: window.contentView!), in: window)
        window.makeFirstResponder(nil)
        await pressKey("\r", code: 36, in: window)
        await settle(window)
        XCTAssertEqual(settings.config.accounts, [], "The key says Required, so Add waits for it")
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
        let settings = SettingsStore(fileURL: file, machine: machine)
        let account = try XCTUnwrap(settings.config.accounts.first)
        secrets.values[account.secretName] = "sk-test"
        machine.setBaseURL(URL(string: "https://gateway.example.com"), forAccount: "work")
        machine.setOn(false, source: "work")

        try settings.deleteAccount(account, secrets: secrets)

        XCTAssertEqual(settings.config.accounts, [])
        XCTAssertEqual(settings.config.models.map(\.key), ["claudeCode:opus"])
        XCTAssertNil(settings.config.defaultModel)
        XCTAssertNil(secrets.values[account.secretName])
        XCTAssertEqual(machine.baseURLs, [:])
        XCTAssertEqual(machine.sourcesOff, [])
    }

    func testEachMacKeepsItsOwnSwitchesAndAddresses() throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(#"""
        {
          "accounts": [{ "id": "gocode", "name": "GoCode", "type": "anthropic", "keyHeader": "bearer" }],
          "models": [{ "source": "claudeCode", "id": "opus" }, { "source": "gocode", "id": "claude-opus-5-5" }]
        }
        """#.utf8).write(to: file)
        let suite = "chatter-tests-\(UUID())"
        let work = SettingsStore(fileURL: file, machine: MachineSettings(defaults: UserDefaults(suiteName: suite)!))
        XCTAssertEqual(work.models.map(\.key), ["claudeCode:opus", "gocode:claude-opus-5-5"], "Everything starts on")

        work.machine.setBaseURL(URL(string: "https://gateway.example.com"), forAccount: "gocode")
        guard case .account(let gateway) = work.models.last?.source else { return XCTFail("GoCode's model must use the account") }
        XCTAssertEqual(gateway.url.absoluteString, "https://gateway.example.com")

        work.machine.setOn(false, source: "gocode")
        XCTAssertEqual(work.models.map(\.key), ["claudeCode:opus"], "Off: its models leave this Mac's picker")
        XCTAssertEqual(work.config.models.count, 2, "The settings file is unchanged")

        let reopened = MachineSettings(defaults: UserDefaults(suiteName: suite)!)
        XCTAssertFalse(reopened.isOn(.account(gateway)), "Kept across launches")
        XCTAssertEqual(reopened.baseURLs["gocode"]?.absoluteString, "https://gateway.example.com")
        let otherMac = MachineSettings(defaults: UserDefaults(suiteName: "chatter-tests-\(UUID())")!)
        XCTAssertEqual(otherMac.models(in: work.config).count, 2, "Another Mac keeps its own choice")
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
