import Foundation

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
