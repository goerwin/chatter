import Foundation

/// An API account you added in Settings › Models, like your company's gateway or your own
/// Anthropic key. Its key is in the Keychain; everything else is in the settings file.
struct Account: Equatable, Hashable, Identifiable, Sendable {
    enum Kind: String, CaseIterable, Sendable {
        /// The Messages API.
        case anthropic
        /// The Responses API.
        case openai
        /// Chat Completions, as Ollama, LM Studio and most gateways serve it.
        case openaiCompatible

        var title: String {
            switch self {
            case .anthropic: "Anthropic"
            case .openai: "OpenAI"
            case .openaiCompatible: "OpenAI-compatible"
            }
        }

        var defaultBaseURL: URL {
            switch self {
            case .anthropic: URL(string: "https://api.anthropic.com")!
            case .openai: URL(string: "https://api.openai.com")!
            case .openaiCompatible: URL(string: "http://localhost:11434")!
            }
        }
    }

    /// How an Anthropic account sends its key. Gateways often want `bearer`.
    enum KeyHeader: String, CaseIterable, Sendable {
        case apiKey = "x-api-key"
        case bearer

        var title: String {
            switch self {
            case .apiKey: "x-api-key"
            case .bearer: "Authorization: Bearer"
            }
        }
    }

    /// Set once from the name; models refer to the account by it, so renaming breaks nothing.
    var id: String
    var name: String
    var kind: Kind
    /// Nil: the kind's default. Without `/v1`.
    var baseURL: URL?
    var keyHeader = KeyHeader.apiKey

    var url: URL { baseURL ?? kind.defaultBaseURL }
    var secretName: String { "account:\(id)" }

    /// Adds the key to a request the way this account sends it.
    func authorize(_ request: inout URLRequest, key: String?) {
        guard let key, !key.isEmpty else { return }
        if kind == .anthropic, keyHeader == .apiKey {
            request.setValue(key, forHTTPHeaderField: "x-api-key")
        } else {
            request.setValue("Bearer \(key)", forHTTPHeaderField: "authorization")
        }
    }

    /// Lower case letters, digits and dashes, starting with a letter or digit.
    static func isValidID(_ id: String) -> Bool {
        id.wholeMatch(of: /[a-z0-9][a-z0-9-]*/) != nil
    }

    /// An ID made from `name`, like "gocode" for "GoCode", that isn't in `taken`.
    static func makeID(from name: String, taken: Set<String>) -> String {
        let words = name.lowercased().split { !($0.isASCII && ($0.isLetter || $0.isNumber)) }
        let base = words.isEmpty ? "account" : words.joined(separator: "-")
        var id = base
        var number = 2
        while taken.contains(id) || ModelSource.builtIn.contains(where: { $0.id == id }) {
            id = "\(base)-\(number)"
            number += 1
        }
        return id
    }

    /// A web address for `baseURL`, or nil.
    static func baseURL(from text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard let url = URL(string: trimmed), url.scheme == "http" || url.scheme == "https", url.host != nil else { return nil }
        return trimmed.hasSuffix("/") ? URL(string: String(trimmed.dropLast())) : url
    }
}
