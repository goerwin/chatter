import AppKit

enum ResponseMarkdown {
    static let codeChipMargin: CGFloat = 4
    /// Space between a code block's box and its text.
    static let codeBlockPadding: CGFloat = 12

    static func render(_ source: String, style: ReadingTextStyle) -> NSAttributedString {
        let base: [NSAttributedString.Key: Any] = [
            .font: style.font, .foregroundColor: NSColor.labelColor, .paragraphStyle: style.paragraphStyle,
        ]
        guard let parsed = try? AttributedString(markdown: source, options: .init(interpretedSyntax: .full)) else {
            return NSAttributedString(string: source, attributes: base)
        }
        let result = NSMutableAttributedString()
        var previous: PresentationIntent?
        var tables: [Int: NSTextTable] = [:]
        for (intent, range) in parsed.runs[\.presentationIntent] {
            let components = intent?.components ?? []
            let paragraph = style.paragraphStyle.mutableCopy() as! NSMutableParagraphStyle
            var attributes = base
            var font = style.font
            var prefix = ""
            var listDepth = 0
            var ordinal: Int?
            var ordered = false
            var itemID: Int?
            var isCode = false
            var table: NSTextTable?
            var row = 0
            var column: Int?
            var isTableHeader = false
            for component in components {
                switch component.kind {
                case .header(let level):
                    font = .systemFont(ofSize: style.fontSize + CGFloat(max(1, 5 - level)) * 2, weight: .semibold)
                case .codeBlock(let languageHint):
                    isCode = true
                    attributes[.codeLanguage] = languageHint ?? ""
                    font = .monospacedSystemFont(ofSize: style.fontSize - 1, weight: .regular)
                    attributes[.codeBlock] = component.identity
                    paragraph.headIndent += codeBlockPadding
                    paragraph.firstLineHeadIndent += codeBlockPadding
                    // Room on the right for the copy button.
                    paragraph.tailIndent = -(codeBlockPadding + 28)
                case .blockQuote:
                    attributes[.blockQuote] = component.identity
                    paragraph.headIndent += 14
                    paragraph.firstLineHeadIndent += 14
                    attributes[.foregroundColor] = NSColor.secondaryLabelColor
                case .listItem(let value):
                    if ordinal == nil { ordinal = value; itemID = component.identity }
                case .orderedList, .unorderedList:
                    if listDepth == 0, case .orderedList = component.kind { ordered = true }
                    listDepth += 1
                case .table(let columns):
                    let existing = tables[component.identity] ?? NSTextTable()
                    existing.numberOfColumns = columns.count
                    existing.setValue(100, type: .percentageValueType, for: .width)
                    tables[component.identity] = existing
                    table = existing
                    if let column, columns.indices.contains(column) {
                        switch columns[column].alignment {
                        case .left: paragraph.alignment = .left
                        case .center: paragraph.alignment = .center
                        case .right: paragraph.alignment = .right
                        @unknown default: break
                        }
                    }
                case .tableHeaderRow:
                    isTableHeader = true
                    font = .systemFont(ofSize: style.fontSize, weight: .semibold)
                case .tableRow(let index): row = index
                case .tableCell(let index): column = index
                default: break
                }
            }
            if let previous {
                let sameContainer = previous.components.last?.identity == components.last?.identity
                let separator = sameContainer ? "\n" : "\n\n"
                let trailing = trailingNewlines(in: result)
                if trailing < separator.count {
                    result.append(NSAttributedString(string: String(separator.dropFirst(trailing)), attributes: base))
                }
            }
            if listDepth > 0 {
                let indentation = CGFloat(listDepth - 1) * 18
                let marker = ordered ? "\(ordinal ?? 1)." : "•"
                // One width for every marker in a list (room for "88."), so the text lines up.
                let markerWidth = ("88." as NSString).size(withAttributes: [.font: font]).width + 4
                paragraph.firstLineHeadIndent += indentation
                paragraph.headIndent += indentation + (ordered ? markerWidth : 18)
                paragraph.tabStops = [NSTextTab(textAlignment: .left, location: paragraph.headIndent)]
                let sameItem = previous?.components.contains { $0.identity == itemID } == true
                if sameItem {
                    paragraph.firstLineHeadIndent = paragraph.headIndent
                } else {
                    prefix = marker + "\t"
                }
            }
            if let table, let column {
                let cell = NSTextTableBlock(table: table, startingRow: row, rowSpan: 1, startingColumn: column, columnSpan: 1)
                cell.setWidth(5, type: .absoluteValueType, for: .padding)
                cell.setWidth(0.5, type: .absoluteValueType, for: .border)
                cell.setBorderColor(.separatorColor)
                if isTableHeader { cell.backgroundColor = .quaternaryLabelColor }
                paragraph.textBlocks = [cell]
            }
            attributes[.font] = font
            attributes[.paragraphStyle] = paragraph
            result.append(NSAttributedString(string: prefix, attributes: attributes))
            for run in parsed[range].runs {
                var inline = attributes
                var runFont = font
                let traits = run.inlinePresentationIntent ?? []
                if traits.contains(.code), !isCode {
                    runFont = .monospacedSystemFont(ofSize: style.fontSize - 1, weight: .regular)
                    inline[.inlineCode] = true
                }
                if traits.contains(.stronglyEmphasized) { runFont = NSFontManager.shared.convert(runFont, toHaveTrait: .boldFontMask) }
                if traits.contains(.emphasized) { runFont = NSFontManager.shared.convert(runFont, toHaveTrait: .italicFontMask) }
                if traits.contains(.strikethrough) { inline[.strikethroughStyle] = NSUnderlineStyle.single.rawValue }
                if let link = run.link { inline[.link] = link }
                inline[.font] = runFont
                let text = traits.contains(.softBreak) ? "\n" : String(parsed[run.range].characters)
                let start = result.length
                result.append(NSAttributedString(string: text, attributes: inline))
                if inline[.inlineCode] != nil, !text.isEmpty {
                    // Room for the chip's rounded edges on both sides, so nearby spaces stay visible.
                    if start > 0 { result.addAttribute(.kern, value: Self.codeChipMargin, range: NSRange(location: start - 1, length: 1)) }
                    result.addAttribute(.kern, value: Self.codeChipMargin, range: NSRange(location: result.length - 1, length: 1))
                }
            }
            previous = intent
        }
        padCodeBlocks(result)
        colorCodeBlocks(result)
        linkBareAddresses(in: result)
        // Keep plain-text replies' final line breaks when Markdown consumes them.
        let trailing = source.reversed().prefix { $0 == "\n" }.count
        let renderedTrailing = trailingNewlines(in: result)
        if trailing > renderedTrailing {
            result.append(NSAttributedString(string: String(repeating: "\n", count: trailing - renderedTrailing), attributes: base))
        }
        return result
    }

    /// Reads `mutableString`, since `string` copies the whole text each time.
    private static func trailingNewlines(in text: NSMutableAttributedString) -> Int {
        let string = text.mutableString
        var start = string.length
        while start > 0, string.character(at: start - 1) == 0x0A { start -= 1 }
        return string.length - start
    }

    /// Space above a code block's first line and below its last, inside its box.
    private static func padCodeBlocks(_ text: NSMutableAttributedString) {
        let string = text.string as NSString
        text.enumerateAttribute(.codeBlock, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            guard value != nil, range.length > 0 else { return }
            let first = string.paragraphRange(for: NSRange(location: range.location, length: 0))
            let last = string.paragraphRange(for: NSRange(location: NSMaxRange(range) - 1, length: 0))
            for (paragraphRange, isFirst) in [(first, true), (last, false)] {
                guard let style = (text.attribute(.paragraphStyle, at: paragraphRange.location, effectiveRange: nil) as? NSParagraphStyle)?
                    .mutableCopy() as? NSMutableParagraphStyle else { continue }
                if isFirst { style.paragraphSpacingBefore = codeBlockPadding - 2 } else { style.paragraphSpacing = codeBlockPadding - 2 }
                text.addAttribute(.paragraphStyle, value: style, range: paragraphRange)
            }
        }
    }

    /// Colors each code block by its language ("ts", "py", "c", "md"...). Untagged blocks stay plain.
    private static func colorCodeBlocks(_ text: NSMutableAttributedString) {
        let string = text.string as NSString
        text.enumerateAttribute(.codeLanguage, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            guard let tag = value as? String, let language = CodeSyntax.Language(tag: tag) else { return }
            var state = CodeSyntax.State()
            string.enumerateSubstrings(in: range, options: [.byLines, .substringNotRequired]) { _, line, _, _ in
                for span in CodeSyntax.line(string.substring(with: line), language: language, state: &state) {
                    let color: NSColor = switch span.token {
                    case .keyword: Palette.Code.keyword
                    case .string: Palette.Code.string
                    case .number: Palette.Code.number
                    case .comment, .markup: Palette.Code.comment
                    case .heading: Palette.Code.heading
                    case .bracket(let depth): Palette.Code.brackets[depth % Palette.Code.brackets.count]
                    }
                    text.addAttribute(.foregroundColor, value: color, range: NSRange(location: line.location + span.range.location, length: span.range.length))
                }
            }
        }
    }

    /// Makes web addresses written as plain text clickable, outside code, and inline code
    /// that is exactly a path to an existing file or folder, like `~/Desktop/demo.mov`.
    static func linkBareAddresses(in text: NSMutableAttributedString, fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) {
        let whole = NSRange(location: 0, length: text.length)
        for (range, url) in webLinks(in: text.string) {
            guard text.attribute(.link, at: range.location, effectiveRange: nil) == nil,
                  text.attribute(.codeBlock, at: range.location, effectiveRange: nil) == nil,
                  text.attribute(.inlineCode, at: range.location, effectiveRange: nil) == nil else { continue }
            text.addAttribute(.link, value: url, range: range)
        }
        let string = text.string as NSString
        text.enumerateAttribute(.inlineCode, in: whole) { value, range, _ in
            guard value != nil else { return }
            let code = string.substring(with: range)
            guard code.hasPrefix("/") || code.hasPrefix("~/"), !code.contains("\n") else { return }
            let path = (code as NSString).expandingTildeInPath
            guard fileExists(path) else { return }
            text.addAttribute(.link, value: URL(fileURLWithPath: path), range: range)
        }
    }

    /// Your message with its web addresses clickable.
    static func linkedPlainText(_ source: String) -> AttributedString {
        var text = AttributedString(source)
        for (range, url) in webLinks(in: source) {
            guard let range = Range(range, in: source), let linkRange = Range(range, in: text) else { continue }
            text[linkRange].link = url
        }
        return text
    }

    private static func webLinks(in text: String) -> [(NSRange, URL)] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) else { return [] }
        return detector.matches(in: text, range: NSRange(location: 0, length: (text as NSString).length)).compactMap { match in
            match.url.flatMap { $0.isFileURL ? nil : (match.range, $0) }
        }
    }
}
