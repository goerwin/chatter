import Foundation

/// Reads the Messages API's streamed events into the reply text. The Anthropic API and
/// Claude Code (`--output-format stream-json`) stream the same events.
struct AnthropicStreamReader {
    private(set) var text = ""
    /// Every content block so far, across responses, as the API needs them to resume a paused turn.
    private(set) var content: [[String: Any]] = []
    private(set) var stopReason: String?
    /// Where this response's blocks start in `content`.
    private var offset = 0
    private var partialInputs: [Int: String] = [:]
    /// A tool call or thinking came after the last text, so the next text starts a new paragraph.
    private var startsNewParagraph = false

    /// Returns true when `text` changed.
    mutating func read(_ event: [String: Any]) throws -> Bool {
        switch event["type"] as? String {
        case "message_start":
            offset = content.count
            return false
        case "content_block_start":
            guard let block = event["content_block"] as? [String: Any], let index = index(of: event) else { return false }
            while content.count <= index { content.append([:]) }
            content[index] = block
            if block["type"] as? String != "text" { startsNewParagraph = true }
            return false
        case "content_block_delta":
            guard let delta = event["delta"] as? [String: Any] else { return false }
            return add(delta, at: index(of: event))
        case "content_block_stop":
            if let index = index(of: event), let json = partialInputs.removeValue(forKey: index), index < content.count {
                content[index]["input"] = (try? JSONSerialization.jsonObject(with: Data(json.utf8))) ?? [String: Any]()
            }
            return false
        case "message_delta":
            stopReason = (event["delta"] as? [String: Any])?["stop_reason"] as? String
            if stopReason == "refusal" { throw ChatGenerationError.refused }
            return false
        case "error":
            let error = event["error"] as? [String: Any]
            throw Self.error(for: error?["type"] as? String, detail: error?["message"] as? String)
        default:
            return false
        }
    }

    private func index(of event: [String: Any]) -> Int? {
        (event["index"] as? Int).map { offset + $0 }
    }

    private mutating func add(_ delta: [String: Any], at index: Int?) -> Bool {
        let block = index.flatMap { $0 < content.count ? $0 : nil }
        switch delta["type"] as? String {
        case "text_delta":
            guard let piece = delta["text"] as? String, !piece.isEmpty else { return false }
            if startsNewParagraph, !text.isEmpty, !text.hasSuffix("\n\n") { text += "\n\n" }
            startsNewParagraph = false
            text += piece
            if let block { content[block]["text"] = (content[block]["text"] as? String ?? "") + piece }
            return true
        case "thinking_delta":
            if let block, let piece = delta["thinking"] as? String {
                content[block]["thinking"] = (content[block]["thinking"] as? String ?? "") + piece
            }
        case "signature_delta":
            if let block { content[block]["signature"] = delta["signature"] }
        case "input_json_delta":
            if let index, let piece = delta["partial_json"] as? String { partialInputs[index, default: ""] += piece }
        case "citations_delta":
            if let block, let citation = delta["citation"] {
                content[block]["citations"] = (content[block]["citations"] as? [Any] ?? []) + [citation]
            }
        default:
            break
        }
        return false
    }

    /// A readable error for an API error type.
    static func error(for type: String?, detail: String?) -> ChatGenerationError {
        switch type {
        case "authentication_error": .needsSetup("Anthropic didn't accept the API key. Check it in Settings › Models.")
        case "permission_error": .failed("This API key can't use this model.")
        case "rate_limit_error": .failed("Anthropic's rate limit was reached. Wait a moment, then retry.")
        case "overloaded_error": .failed("Claude is busy right now. Retry in a moment.")
        default: .failed(detail.map { "Claude returned an error: \($0)" } ?? "Claude returned an error. Retry.")
        }
    }
}
