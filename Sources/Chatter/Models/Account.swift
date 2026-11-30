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

/// Sending requests to an account's API.
@MainActor
enum APIRequest {
    /// A request to `path` under the account's address, with its key and the headers its API needs.
    static func make(_ account: Account, path: String, key: String?) -> URLRequest {
        var request = URLRequest(url: account.url.appending(path: path))
        account.authorize(&request, key: key)
        if account.kind == .anthropic { request.setValue("2026-10-21", forHTTPHeaderField: "anthropic-version") }
        return request
    }

    /// A JSON POST to `path`.
    static func post(_ account: Account, path: String, key: String?, body: [String: Any]) throws -> URLRequest {
        var request = make(account, path: path, key: key)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "content-type")
        request.httpBody = try JSONSerialization.data(withJSONObject: body)
        return request
    }

    /// Sends a request and returns the response as it arrives. Throws the API's error, or
    /// explains a server that doesn't answer.
    static func send(_ request: URLRequest, with session: URLSession, account: Account) async throws -> URLSession.AsyncBytes {
        let bytes: URLSession.AsyncBytes, response: URLResponse
        do {
            (bytes, response) = try await session.bytes(for: request)
        } catch let error as URLError where [.cannotConnectToHost, .cannotFindHost, .networkConnectionLost, .timedOut].contains(error.code) {
            throw ChatGenerationError.needsSetup(
                "Nothing is answering at \(account.url.absoluteString). Check \(account.name)'s address in Settings › Models"
                    + (account.kind == .openaiCompatible ? ", or start the server (Ollama, LM Studio)." : ".")
            )
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else { throw self.error(in: try await body(bytes), status: status, account: account) }
        return bytes
    }

    /// The whole body of a response.
    static func body(_ bytes: URLSession.AsyncBytes) async throws -> Data {
        var data = Data()
        for try await byte in bytes { data.append(byte) }
        return data
    }

    /// The JSON objects of a server-sent event stream, one per `data:` line.
    static func events(_ bytes: URLSession.AsyncBytes) -> some AsyncSequence<[String: Any], any Error> {
        bytes.lines.compactMap { line in
            guard line.hasPrefix("data:") else { return nil }
            return try? JSONSerialization.jsonObject(with: Data(line.dropFirst(5).utf8)) as? [String: Any]
        }
    }

    /// The error in a failed response's body: `{ "error": { "type": …, "message": … } }` from
    /// Anthropic; `{ "error": { "message": … } }` or `{ "error": "…" }` from OpenAI-style APIs.
    private static func error(in body: Data, status: Int, account: Account) -> ChatGenerationError {
        let error = (try? JSONSerialization.jsonObject(with: body) as? [String: Any])?["error"]
        let detail = (error as? [String: Any])?["message"] as? String ?? error as? String ?? "HTTP \(status)"
        if account.kind == .anthropic {
            return AnthropicStreamReader.error(for: (error as? [String: Any])?["type"] as? String, detail: detail)
        }
        if status == 401 { return .needsSetup("\(account.name) didn't accept the API key. Check it in Settings › Models.") }
        if status == 429 { return .failed("\(account.name)'s rate limit was reached. Wait a moment, then retry. (\(detail))") }
        return .failed("\(account.name) couldn't answer: \(detail)")
    }

    static func missingKey(_ account: Account) -> ChatGenerationError {
        .needsSetup("Add your API key for \(account.name) in Settings › Models to use this model.")
    }
}
