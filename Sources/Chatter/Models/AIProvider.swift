@MainActor
protocol AIProvider {
    /// Streams the whole reply so far to `onUpdate` each time it grows.
    func generate(messages: [ChatMessage], onUpdate: @MainActor (String) -> Void) async throws
}
