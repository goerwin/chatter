import XCTest
@testable import Chatter

@MainActor
final class ModelSearchTests: XCTestCase {
    private let models = [
        ModelCatalog.Item(id: "claude-opus-5-5", name: "Claude Opus 5.5"),
        ModelCatalog.Item(id: "gpt-5.5", name: "gpt-5.5"),
        ModelCatalog.Item(id: "qwen3:8b", name: "Qwen 3 Instruct"),
    ]

    private func search(_ text: String) -> [String] {
        models.filter { $0.matches(text) }.map(\.id)
    }

    func testAnEmptySearchShowsEveryModel() {
        XCTAssertEqual(search(""), ["claude-opus-5-5", "gpt-5.5", "qwen3:8b"])
        XCTAssertEqual(search("   "), ["claude-opus-5-5", "gpt-5.5", "qwen3:8b"])
    }

    func testFindsModelsByNameOrIDIgnoringCase() {
        XCTAssertEqual(search("OPUS"), ["claude-opus-5-5"])
        XCTAssertEqual(search("instruct"), ["qwen3:8b"])
        XCTAssertEqual(search("qwen3:8"), ["qwen3:8b"])
    }

    func testEveryWordMustMatch() {
        XCTAssertEqual(search("claude 5.5"), ["claude-opus-5-5"])
        XCTAssertEqual(search("5.5"), ["claude-opus-5-5", "gpt-5.5"])
        XCTAssertEqual(search("claude gpt"), [])
    }
}
