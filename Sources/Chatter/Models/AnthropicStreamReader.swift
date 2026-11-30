import Foundation

/// Reads the Messages API's streamed events into the reply text. The Anthropic API and
/// Claude Code (`--output-format stream-json`) stream the same events.
struct AnthropicStreamReader {
    private(set) var text = ""

    /// Returns true when `text` changed.
    mutating func read(_ event: [String: Any]) throws -> Bool {
        switch event["type"] as? String {
        case "content_block_delta":
            guard let delta = event["delta"] as? [String: Any], delta["type"] as? String == "text_delta",
                  let piece = delta["text"] as? String, !piece.isEmpty else { return false }
            text += piece
            return true
        case "message_delta":
            if (event["delta"] as? [String: Any])?["stop_reason"] as? String == "refusal" {
                throw ChatGenerationError.refused
            }
            return false
        case "error":
            let error = event["error"] as? [String: Any]
            throw ChatGenerationError.failed(Self.message(for: error?["type"] as? String, detail: error?["message"] as? String))
        default:
            return false
        }
    }

    /// A readable message for an API error type.
    static func message(for type: String?, detail: String?) -> String {
        switch type {
        case "authentication_error": "Anthropic didn't accept the API key. Check it in Settings › Models."
        case "permission_error": "This API key can't use this model."
        case "rate_limit_error": "Anthropic's rate limit was reached. Wait a moment, then retry."
        case "overloaded_error": "Claude is busy right now. Retry in a moment."
        default: detail.map { "Claude returned an error: \($0)" } ?? "Claude returned an error. Retry."
        }
    }
}
