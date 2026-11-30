import Foundation

/// Finds what in plain text should open when clicked: web addresses, and paths to files
/// or folders that exist on this Mac (like "/Users/me/notes.pdf" or "~/Desktop/demo.mov").
/// Opening them is left to macOS, which picks the right app.
enum LinkFinder {
    struct Link: Equatable {
        /// UTF-16, like `NSString`.
        var range: NSRange
        var url: URL
    }

    /// Where a path can start: "/" or "~/", not inside a word or a web address.
    private static let pathStart = try! NSRegularExpression(pattern: #"(?<![\w.:/~-])(?:~/|/)[^\s`'"<>\[\]{}|]"#)
    /// Characters a path in plain text never spans.
    private static let pathStops = CharacterSet(charactersIn: "\n`'\"<>[]{}|")

    static func links(in text: String, fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> [Link] {
        let whole = NSRange(location: 0, length: (text as NSString).length)
        var links: [Link] = []
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            links = detector.matches(in: text, range: whole).compactMap { match in
                match.url.flatMap { $0.isFileURL ? nil : Link(range: match.range, url: $0) }
            }
        }
        let string = text as NSString
        var searchFrom = 0
        for match in pathStart.matches(in: text, range: whole) where match.range.location >= searchFrom {
            guard !links.contains(where: { NSLocationInRange(match.range.location, $0.range) }),
                  let link = longestExistingPath(in: string, from: match.range.location, fileExists: fileExists) else { continue }
            links.append(link)
            searchFrom = NSMaxRange(link.range)
        }
        return links.sorted { $0.range.location < $1.range.location }
    }

    /// A path in plain text can contain spaces ("RD Day 9.16.mov"), so where it ends is
    /// unclear. This tries the rest of the line, then shorter pieces word by word, and
    /// keeps the longest one that exists.
    private static func longestExistingPath(in text: NSString, from start: Int, fileExists: (String) -> Bool) -> Link? {
        var end = start
        while end < text.length, let scalar = UnicodeScalar(text.character(at: end)), !pathStops.contains(scalar) { end += 1 }
        var candidate = text.substring(with: NSRange(location: start, length: end - start))
        while !candidate.isEmpty {
            // Leave out sentence punctuation after the path.
            let trimmed = candidate.replacingOccurrences(of: #"[\s.,;:!?)]+$"#, with: "", options: .regularExpression)
            let path = (trimmed as NSString).expandingTildeInPath
            if trimmed.count > 2, fileExists(path) {
                return Link(range: NSRange(location: start, length: (trimmed as NSString).length), url: URL(fileURLWithPath: path))
            }
            // Drop the last word and try again.
            guard let space = trimmed.range(of: " ", options: .backwards) else { return nil }
            candidate = String(trimmed[..<space.lowerBound])
        }
        return nil
    }
}
