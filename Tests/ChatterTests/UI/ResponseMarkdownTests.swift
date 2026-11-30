import AppKit
import XCTest
@testable import Chatter

@MainActor
final class ResponseMarkdownTests: XCTestCase {
    func testRepliesRenderMarkdown() async throws {
        let markdown = """
        # A useful reply

        Some **bold**, *italic*, ~~removed~~ and `inline code` with a [link](https://example.com).

        - First item
        - Second item
          - Nested item

        3. Third item
        4. Fourth item

        > A quoted sentence.

        ```swift
        let greeting = "Hello"
        print(greeting)
        ```

        | Name | Value |
        | :--- | ---: |
        | Greeting | Hello |
        """
        var chat = Chat()
        chat.messages = [ChatMessage(role: .user, content: "Help"), ChatMessage(role: .assistant, content: markdown)]
        let model = ChatsModel(storage: InMemoryChatStorage([chat]), provider: ScriptedProvider())
        model.selectedChatID = chat.id
        let window = await makeWindow(model: model)
        defer { window.close() }
        let reply = try XCTUnwrap(descendants(of: SelectableTextView.self, in: window.contentView!).first)
        XCTAssertTrue(reply.string.hasPrefix("A useful reply\n"))
        XCTAssertFalse(reply.string.contains("**"))
        XCTAssertFalse(reply.string.contains("```"))
        XCTAssertTrue(reply.string.contains("•\tFirst item\n•\tSecond item"))
        XCTAssertTrue(reply.string.contains("3.\tThird item\n4.\tFourth item"))
        XCTAssertTrue(reply.string.contains("let greeting = \"Hello\"\nprint(greeting)"))
        XCTAssertTrue(reply.isSelectable)
        let content = reply.attributedString()
        let boldFont = try XCTUnwrap(content.attribute(.font, at: (reply.string as NSString).range(of: "bold").location, effectiveRange: nil) as? NSFont)
        XCTAssertTrue(boldFont.fontDescriptor.symbolicTraits.contains(.bold))
        let headingFont = try XCTUnwrap(content.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        XCTAssertGreaterThan(headingFont.pointSize, ReadingTextStyle.body.fontSize)
        let link = content.attribute(.link, at: (reply.string as NSString).range(of: "link").location, effectiveRange: nil) as? URL
        XCTAssertEqual(link?.absoluteString, "https://example.com")
        let codeFont = try XCTUnwrap(content.attribute(.font, at: (reply.string as NSString).range(of: "let greeting").location, effectiveRange: nil) as? NSFont)
        XCTAssertTrue(codeFont.isFixedPitch)
        let italicFont = try XCTUnwrap(content.attribute(.font, at: (reply.string as NSString).range(of: "italic").location, effectiveRange: nil) as? NSFont)
        XCTAssertTrue(italicFont.fontDescriptor.symbolicTraits.contains(.italic))
        XCTAssertEqual(content.attribute(.strikethroughStyle, at: (reply.string as NSString).range(of: "removed").location, effectiveRange: nil) as? Int, NSUnderlineStyle.single.rawValue)
        let layout = try XCTUnwrap(reply.layoutManager)
        let container = try XCTUnwrap(reply.textContainer)
        func bounds(of text: String) -> NSRect {
            let range = (reply.string as NSString).range(of: text)
            return layout.boundingRect(forGlyphRange: layout.glyphRange(forCharacterRange: range, actualCharacterRange: nil), in: container)
        }
        XCTAssertEqual(bounds(of: "Name").minY, bounds(of: "Value").minY, accuracy: 1)
        XCTAssertLessThan(bounds(of: "Name").maxX, bounds(of: "Value").minX)
        XCTAssertLessThan(bounds(of: "Name").minY, bounds(of: "Greeting").minY)
        XCTAssertLessThanOrEqual(bounds(of: "Greeting").maxY, reply.bounds.maxY)
    }

    func testGrowingReplyReformatsCompletedMarkdown() async throws {
        let provider = ScriptedProvider()
        let model = ChatsModel(storage: InMemoryChatStorage(), provider: provider)
        let window = await makeWindow(model: model)
        defer { window.close() }
        model.draft = "Hi"
        model.send()
        await waitUntil { provider.requests.count == 1 }
        provider.update("A **growing")
        await settle(window)
        provider.update("A **growing reply**")
        await settle(window)
        let text = try XCTUnwrap(descendants(of: SelectableTextView.self, in: window.contentView!).first)
        XCTAssertEqual(text.string, "A growing reply")
        provider.update("```swift\nlet value = 1")
        await settle(window)
        XCTAssertTrue(text.string.contains("let value = 1"))
    }

    func testNumberedItemsLineUpAndInlineCodeIsAChip() throws {
        let text = SelectableTextView(style: .body)
        text.update("1. Heat water\n2. Steep for `2` minutes\n10. Taste", rendersMarkdown: true)
        _ = text.measuredSize(width: 400)
        let layout = try XCTUnwrap(text.layoutManager)
        func x(of word: String) -> CGFloat {
            let range = (text.string as NSString).range(of: word)
            return layout.location(forGlyphAt: layout.glyphIndexForCharacter(at: range.location)).x
        }
        XCTAssertEqual(x(of: "Heat"), x(of: "Steep"), accuracy: 0.5)
        XCTAssertEqual(x(of: "Heat"), x(of: "Taste"), accuracy: 0.5)
        let code = (text.string as NSString).range(of: "2 minutes").location
        XCTAssertNotNil(text.textStorage?.attribute(.inlineCode, at: code, effectiveRange: nil))
        XCTAssertNil(text.textStorage?.attribute(.backgroundColor, at: code, effectiveRange: nil))
    }

    func testEachCodeBlockHasACopyButtonForJustItsCode() async throws {
        var chat = Chat()
        chat.messages = [
            ChatMessage(role: .user, content: "Show me"),
            ChatMessage(role: .assistant, content: "Run this:\n\n```sh\nmake test\nmake build\n```\n\nThen this:\n\n```\necho done\n```"),
        ]
        let model = ChatsModel(storage: InMemoryChatStorage([chat]), provider: ScriptedProvider())
        model.selectedChatID = chat.id
        let pasteboard = NSPasteboard(name: .init("chatter-tests-\(UUID())"))
        let window = await makeWindow(model: model, pasteboard: pasteboard)
        defer { window.close() }

        let buttons = descendants(of: CodeCopyButton.self, in: window.contentView!)
        XCTAssertEqual(buttons.count, 2)
        XCTAssertTrue(buttons.allSatisfy(\.isHidden), "Copy buttons show only while hovering their block")
        XCTAssertLessThan(buttons[0].frame.minY, buttons[1].frame.minY)
        buttons[0].performClick(nil)
        XCTAssertEqual(pasteboard.string(forType: .string), "make test\nmake build")
        buttons[1].performClick(nil)
        XCTAssertEqual(pasteboard.string(forType: .string), "echo done")
    }

    func testBareAddressesBecomeLinksOutsideCode() {
        let rendered = ResponseMarkdown.render("See https://example.com/docs for more.\n\n`https://inline.example`\n\n```\ncurl https://code.example\n```", style: .body)
        let text = rendered.string as NSString
        let link = rendered.attribute(.link, at: text.range(of: "https://example.com/docs").location, effectiveRange: nil) as? URL
        XCTAssertEqual(link?.absoluteString, "https://example.com/docs")
        XCTAssertNil(rendered.attribute(.link, at: text.range(of: "https://inline.example").location, effectiveRange: nil))
        XCTAssertNil(rendered.attribute(.link, at: text.range(of: "https://code.example").location, effectiveRange: nil))

        let mine = ResponseMarkdown.linkedPlainText("Read https://example.com please")
        XCTAssertEqual(mine.runs.compactMap(\.link).map(\.absoluteString), ["https://example.com"])
    }

    func testExistingFilePathsOpenWhenClicked() {
        let existing: Set<String> = ["/Users/me/notes.pdf", NSString("~/Desktop/demo.mov").expandingTildeInPath, "/Users/me/Downloads/RD Day 9.16.mov"]
        let exists: (String) -> Bool = { existing.contains($0) }
        let source = "Open /Users/me/notes.pdf, then `~/Desktop/demo.mov`. Not /Users/me/missing.txt or `ls /Users/me/notes.pdf`."
        let rendered = NSMutableAttributedString(attributedString: ResponseMarkdown.render(source, style: .body))
        rendered.removeAttribute(.link, range: NSRange(location: 0, length: rendered.length))
        ResponseMarkdown.linkBareAddresses(in: rendered, fileExists: exists)
        let text = rendered.string as NSString
        func link(_ fragment: String, at occurrence: Int = 0) -> URL? {
            var range = text.range(of: fragment)
            for _ in 0..<occurrence { range = text.range(of: fragment, range: NSRange(location: NSMaxRange(range), length: text.length - NSMaxRange(range))) }
            return rendered.attribute(.link, at: range.location, effectiveRange: nil) as? URL
        }
        XCTAssertEqual(link("/Users/me/notes.pdf")?.path, "/Users/me/notes.pdf")
        XCTAssertEqual(link("~/Desktop/demo.mov")?.path, NSString("~/Desktop/demo.mov").expandingTildeInPath)
        XCTAssertNil(link("/Users/me/missing.txt"), "Paths that don't exist stay text")
        XCTAssertNil(link("/Users/me/notes.pdf", at: 1), "A path inside a longer piece of code stays code")

        let mine = ResponseMarkdown.linkedPlainText("See /Users/me/notes.pdf.", fileExists: exists)
        XCTAssertEqual(mine.runs.compactMap(\.link).map(\.path), ["/Users/me/notes.pdf"])

        // Spaces: the longest piece of the line that exists.
        let spaced = ResponseMarkdown.linkedPlainText("Watch /Users/me/Downloads/RD Day 9.16.mov, it's the demo.", fileExists: exists)
        let linked = spaced.runs.filter { $0.link != nil }.map { String(spaced[$0.range].characters) }
        XCTAssertEqual(linked, ["/Users/me/Downloads/RD Day 9.16.mov"])
    }
}
