import AppKit
import XCTest
@testable import Chatter

final class CodeSyntaxTests: XCTestCase {
    private func tokens(_ line: String, _ tag: String, state: inout CodeSyntax.State) -> [String: CodeSyntax.Token] {
        let language = CodeSyntax.Language(tag: tag)!
        let text = line as NSString
        return Dictionary(CodeSyntax.line(line, language: language, state: &state).map { (text.substring(with: $0.range), $0.token) },
                          uniquingKeysWith: { first, _ in first })
    }

    private func tokens(_ line: String, _ tag: String) -> [String: CodeSyntax.Token] {
        var state = CodeSyntax.State()
        return tokens(line, tag, state: &state)
    }

    func testCommonLanguagesColorKeywordsStringsNumbersAndComments() {
        let ts = tokens(#"const total: number = sum("a", 42) // done"#, "ts")
        XCTAssertEqual(ts["const"], .keyword)
        XCTAssertEqual(ts[#""a""#], .string)
        XCTAssertEqual(ts["42"], .number)
        XCTAssertEqual(ts["// done"], .comment)

        let python = tokens("def greet(name): return f'hi {name}'  # say hi", "py")
        XCTAssertEqual(python["def"], .keyword)
        XCTAssertEqual(python["# say hi"], .comment)

        var state = CodeSyntax.State()
        XCTAssertEqual(tokens("int main() { /* start", "c", state: &state)["/* start"], .comment)
        XCTAssertTrue(state.inComment)
        XCTAssertEqual(tokens("still a comment */ return 0;", "c", state: &state)["still a comment */"], .comment)
        XCTAssertNil(tokens("plain text", "c")["plain"], "Words that aren't keywords stay plain")
    }

    func testBracketsAreColoredByHowDeepTheyNestAcrossLines() {
        var state = CodeSyntax.State()
        let spans = CodeSyntax.line("f(a[0], {", language: .javascript, state: &state).compactMap { span -> Int? in
            if case .bracket(let depth) = span.token { depth } else { nil }
        }
        XCTAssertEqual(spans, [0, 1, 1, 1])
        XCTAssertEqual(state.bracketDepth, 2)
        let closing = CodeSyntax.line("})", language: .javascript, state: &state).compactMap { span -> Int? in
            if case .bracket(let depth) = span.token { depth } else { nil }
        }
        XCTAssertEqual(closing, [1, 0])
    }

    func testMarkdownBlocksColorTheirSyntax() {
        XCTAssertEqual(tokens("## Setup", "md")["## Setup"], .heading)
        let item = tokens("- Run `make test` and **see** [docs](https://example.com)", "markdown")
        XCTAssertEqual(item["-"], .markup)
        XCTAssertEqual(item["`make test`"], .string)
        XCTAssertEqual(item["**"], .markup)
        XCTAssertEqual(item["(https://example.com)"], .string)
    }

    @MainActor
    func testRepliesColorTaggedCodeBlocksOnly() {
        let rendered = ResponseMarkdown.render("```ts\nconst x = 1\n```\n\n```\nconst y = 2\n```", style: .body)
        let text = rendered.string as NSString
        func color(of word: String) -> NSColor? {
            rendered.attribute(.foregroundColor, at: text.range(of: word).location, effectiveRange: nil) as? NSColor
        }
        XCTAssertEqual(color(of: "const x"), Palette.Code.keyword)
        XCTAssertNotEqual(color(of: "const y"), Palette.Code.keyword, "A block without a language stays plain")
    }
}
