import Foundation
import XCTest
@testable import Chatter

@MainActor
final class ConfigTests: XCTestCase {
    func testAnEmptyFileKeepsTheDefaults() throws {
        let config = try Config.parse(Data("{\n}\n".utf8))
        XCTAssertEqual(config, Config())
        XCTAssertEqual(config.shortcut(for: .nextChat)?.text, "alt+l")
        XCTAssertEqual(config.shortcut(for: .sendNow)?.text, "cmd+enter")
    }

    func testReadsLayoutAccentAndShortcuts() throws {
        let config = try Config.parse(Data(#"""
        {
          "layout": "inset",
          "accentColor": { "light": "#4f56d9", "dark": "#7c83ff" },
          "shortcuts": { "Chat: Next Chat": "cmd+shift+down", "File: New Chat": "" }
        }
        """#.utf8))
        XCTAssertEqual(config.layout, .inset)
        XCTAssertEqual(config.accentColor?.dark, RGBColor(hex: "#7c83ff"))
        XCTAssertEqual(config.shortcut(for: .nextChat)?.text, "cmd+shift+down")
        XCTAssertNil(config.shortcut(for: .newChat))
        XCTAssertEqual(config.shortcut(for: .previousChat)?.text, "alt+h")
    }

    func testAKeyTakenFromAnotherCommandLeavesItWithoutOne() throws {
        let config = try Config.parse(Data(#"{ "shortcuts": { "Chat: Next Chat": "alt+h" } }"#.utf8))
        XCTAssertEqual(config.shortcut(for: .nextChat)?.text, "alt+h")
        XCTAssertNil(config.shortcut(for: .previousChat))
    }

    func testDefaultModelAndEffortForChatsFromOtherApps() throws {
        let haiku = ModelEntry(source: .claudeCode, id: "haiku", name: "Haiku")
        XCTAssertNil(try Config.parse(Data("{}".utf8)).defaultSelection(in: [haiku]), "Unset: the one you used last")
        let config = try Config.parse(Data(#"{ "defaultModel": "claudeCode:haiku", "defaultEffort": "low" }"#.utf8))
        XCTAssertEqual(config.defaultSelection(in: [haiku]), ModelSelection(key: "claudeCode:haiku", effort: .low))
        XCTAssertEqual(config.defaultSelection(in: []), ModelSelection(effort: .low), "A default model that's off on this Mac is skipped")
    }

    func testMistakesExplainHowToFixThem() {
        let cases: [(String, String)] = [
            (#"{ "layout": "wide" }"#, #""layout" must be one of "studio", "inset"."#),
            (#"{ "accentColor": "blue" }"#, ##""accentColor" must be a color like "#7c83ff""##),
            (#"{ "theme": "dark" }"#, #"Unknown setting "theme""#),
            (#"{ "shortcuts": { "Chat: Jump": "alt+j" } }"#, #"There's no command named "Chat: Jump""#),
            (#"{ "shortcuts": { "Chat: Next Chat": "hyper+l" } }"#, #""hyper+l" isn't a shortcut"#),
            (#"{ "shortcuts": { "Chat: Next Chat": "alt+j", "Chat: Previous Chat": "alt+j" } }"#, #""alt+j" is set for both"#),
            (#"{ "defaultModel": "haiku" }"#, #""defaultModel" must be a source and a model ID, like "claudeCode:haiku"."#),
            (#"{ "defaultEffort": "huge" }"#, #""defaultEffort" must be one of "low""#),
            ("{ layout: }", "It isn't valid JSON"),
        ]
        for (json, expected) in cases {
            XCTAssertThrowsError(try Config.parse(Data(json.utf8)), json) { error in
                XCTAssertTrue((error as? ConfigError)?.message.contains(expected) == true, "\(error)")
            }
        }
    }

    func testSavingTheFileAppliesItAndABadFileKeepsTheLastGoodSettings() throws {
        let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: directory) }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let file = directory.appending(path: "config.json")
        let store = SettingsStore(fileURL: file)
        XCTAssertEqual(store.config, Config())

        try Data(#"{ "layout": "inset" }"#.utf8).write(to: file)
        store.reloadIfChanged()
        XCTAssertEqual(store.config.layout, .inset)

        try Data(#"{ "layout": "wide!" }"#.utf8).write(to: file)
        store.reloadIfChanged()
        XCTAssertEqual(store.config.layout, .inset)
        XCTAssertNotNil(store.error)
    }

    /// The README's tables come from the code, so a forgotten `make docs` fails the tests.
    func testReadmeIsUpToDate() throws {
        let readme = try String(
            contentsOf: URL(fileURLWithPath: #filePath).appending(path: "../../../../README.md").standardized, encoding: .utf8
        )
        func section(_ name: String) -> String? {
            guard let start = readme.range(of: "<!-- \(name):start"),
                  let lineEnd = readme[start.upperBound...].firstIndex(of: "\n"),
                  let end = readme.range(of: "<!-- \(name):end -->") else { return nil }
            return String(readme[readme.index(after: lineEnd)..<end.lowerBound])
        }
        XCTAssertEqual(section("settings"), Config.settingsMarkdown, "README.md's settings are out of date: run make docs")
        XCTAssertEqual(section("shortcuts"), Command.markdown, "README.md's shortcuts are out of date: run make docs")
    }
}
