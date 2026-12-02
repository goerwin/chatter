import Foundation

/// A model you turned on: it appears in the picker, in the order of the `models` setting.
struct ModelEntry: Equatable, Hashable, Sendable {
    var source: ModelSource
    /// What the source calls it, like "opus" or "claude-opus-5-5".
    var id: String
    /// What the picker shows.
    var name: String
    /// The default effort, for sources that support it. Nil leaves it to the model.
    var effort: Effort?

    /// Identifies the entry across launches.
    var key: String { "\(source.id):\(id)" }

    /// The name with its source, like "GoCode · Claude Opus 5.5", since two sources can have
    /// a model with the same name. Once when they're the same, like "Apple Intelligence".
    var fullName: String { name == source.title ? name : "\(source.title) · \(name)" }

    /// What a reply shows while it starts, like "Asking Claude Code…".
    var preparationMessage: String {
        switch source {
        case .claudeCode: "Asking Claude Code…"
        case .codex: "Asking Codex…"
        case .appleIntelligence: "Thinking with Apple Intelligence…"
        // Local servers load the model on its first message, which can take a while.
        case .account(let account): account.kind == .openaiCompatible ? "Loading \(id)…" : "Thinking…"
        }
    }
}

/// The model and effort a chat uses. Each chat keeps its own.
struct ModelSelection: Equatable, Codable, Sendable {
    /// A `ModelEntry.key`. Missing or removed: the first model in the picker.
    var key: String?
    /// Nil: the model's default effort.
    var effort: Effort?

    /// The model this selection uses among `models`.
    func entry(in models: [ModelEntry]) -> ModelEntry? {
        models.first { $0.key == key } ?? models.first
    }

    /// The effort the next reply uses with `entry`.
    func effort(for entry: ModelEntry) -> Effort? {
        entry.source.supportsEffort ? effort ?? entry.effort : nil
    }
}
