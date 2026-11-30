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

    /// A path starts at "/" or "~/", not inside a word or a web address, and runs to the
    /// next space or quote.
    private static let pathPattern = try! NSRegularExpression(pattern: #"(?<![\w.:/~-])(?:~/|/)[^\s`'"<>\[\]{}|]+"#)

    static func links(in text: String, fileExists: (String) -> Bool = { FileManager.default.fileExists(atPath: $0) }) -> [Link] {
        let whole = NSRange(location: 0, length: (text as NSString).length)
        var links: [Link] = []
        if let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue) {
            links = detector.matches(in: text, range: whole).compactMap { match in
                match.url.flatMap { $0.isFileURL ? nil : Link(range: match.range, url: $0) }
            }
        }
        for match in pathPattern.matches(in: text, range: whole) {
            // Leave out sentence punctuation after the path.
            var range = match.range
            let candidate = (text as NSString).substring(with: range)
            let trimmed = candidate.replacingOccurrences(of: #"[.,;:!?)]+$"#, with: "", options: .regularExpression)
            range.length = (trimmed as NSString).length
            let path = (trimmed as NSString).expandingTildeInPath
            guard trimmed.count > 2, !links.contains(where: { NSIntersectionRange($0.range, range).length > 0 }),
                  fileExists(path) else { continue }
            links.append(Link(range: range, url: URL(fileURLWithPath: path)))
        }
        return links.sorted { $0.range.location < $1.range.location }
    }
}
