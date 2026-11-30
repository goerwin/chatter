import Foundation

/// A model behind an OpenAI account: the Responses API at the account's address, with its key
/// from the Keychain. Replies stream.
@MainActor
final class OpenAIProvider: AIProvider {
    private let account: Account
    private let model: String
    private let effort: Effort?
    private let instructions: String?
    private let secrets: any SecretStore
    private let session: URLSession

    init(account: Account, model: String, effort: Effort? = nil, instructions: String? = nil, secrets: any SecretStore, session: URLSession = .shared) {
        self.account = account
        self.model = model
        self.effort = effort
        self.instructions = instructions
        self.secrets = secrets
        self.session = session
    }

    func generate(messages: [ChatMessage], onUpdate: @MainActor (String) -> Void) async throws {
        guard let key = secrets.secret(account.secretName), !key.isEmpty else { throw APIRequest.missingKey(account) }
        let bytes = try await APIRequest.send(request(messages: messages, key: key), with: session, account: account)
        var text = ""
        for try await event in APIRequest.events(bytes) {
            try Task.checkCancellation()
            switch event["type"] as? String {
            case "response.output_text.delta":
                guard let piece = event["delta"] as? String, !piece.isEmpty else { continue }
                text += piece
                onUpdate(text)
            case "response.refusal.delta":
                // A declined reply's partial text isn't an answer.
                onUpdate("")
                throw ChatGenerationError.refused
            case "response.failed":
                let error = (event["response"] as? [String: Any])?["error"] as? [String: Any]
                throw ChatGenerationError.failed("\(account.name) couldn't answer: \(error?["message"] as? String ?? "the reply failed.")")
            case "error":
                throw ChatGenerationError.failed("\(account.name) couldn't answer: \(event["message"] as? String ?? "unknown error.")")
            default:
                continue
            }
        }
    }

    private func request(messages: [ChatMessage], key: String) throws -> URLRequest {
        var body: [String: Any] = [
            "model": model,
            "stream": true,
            // Chatter sends the whole chat each time, so OpenAI doesn't need to keep it.
            "store": false,
            "input": ChatMessage.context(messages).map { ["role": $0.role.rawValue, "content": $0.content] },
        ]
        if let effort { body["reasoning"] = ["effort": Self.reasoningEffort(effort)] }
        if let instructions, !instructions.isEmpty { body["instructions"] = instructions }
        return try APIRequest.post(account, path: "v1/responses", key: key, body: body)
    }

    /// OpenAI's highest level is `xhigh`.
    static func reasoningEffort(_ effort: Effort) -> String {
        effort == .max ? Effort.xhigh.rawValue : effort.rawValue
    }
}
