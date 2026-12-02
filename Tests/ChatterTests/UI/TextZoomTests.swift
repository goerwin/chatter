import AppKit
import XCTest
@testable import Chatter

@MainActor
final class TextZoomTests: XCTestCase {
    func testZoomChangesTheMessagesAndMessageBoxText() async throws {
        let suite = "chatter-tests-\(UUID())"
        let settings = SettingsStore(
            fileURL: FileManager.default.temporaryDirectory.appending(path: "\(UUID())/config.json"),
            machine: MachineSettings(defaults: UserDefaults(suiteName: suite)!)
        )
        var chat = Chat()
        chat.messages = [ChatMessage(role: .user, content: "Hi"), ChatMessage(role: .assistant, content: "Hello there")]
        let model = ChatsModel(storage: InMemoryChatStorage([chat]), provider: ScriptedProvider())
        model.selectedChatID = chat.id
        let window = await makeWindow(model: model, settings: settings)
        defer { window.close() }
        let reply = try XCTUnwrap(descendants(of: SelectableTextView.self, in: window.contentView!).first)
        XCTAssertEqual(try composer(in: window).font?.pointSize, 14)
        XCTAssertEqual(reply.textStorage?.attribute(.font, at: 0, effectiveRange: nil).map { ($0 as! NSFont).pointSize }, 14)

        settings.machine.zoom(bigger: true)
        settings.machine.zoom(bigger: true)
        await settle(window)
        XCTAssertEqual(try composer(in: window).font?.pointSize, 16)
        XCTAssertEqual(reply.textStorage?.attribute(.font, at: 0, effectiveRange: nil).map { ($0 as! NSFont).pointSize }, 16)

        XCTAssertEqual(MachineSettings(defaults: UserDefaults(suiteName: suite)!).textSize, 16, "Kept for the next launch")
        settings.machine.resetZoom()
        await settle(window)
        XCTAssertEqual(try composer(in: window).font?.pointSize, 14)
    }

    func testZoomStopsAtTheSmallestAndBiggestSizes() {
        let machine = MachineSettings(defaults: UserDefaults(suiteName: "chatter-tests-\(UUID())")!)
        for _ in 0..<20 { machine.zoom(bigger: false) }
        XCTAssertEqual(machine.textSize, MachineSettings.textSizes.first)
        XCTAssertFalse(machine.canZoomOut)
        for _ in 0..<20 { machine.zoom(bigger: true) }
        XCTAssertEqual(machine.textSize, MachineSettings.textSizes.last)
        XCTAssertFalse(machine.canZoomIn)
    }
}
