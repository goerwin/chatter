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
            throw Self.error(for: error?["type"] as? String, detail: error?["message"] as? String)
        default:
            return false
        }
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
