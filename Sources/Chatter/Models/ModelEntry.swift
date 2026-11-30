import Foundation

/// Where a model comes from: one of the built-in sources, or an account you added.
enum ModelSource: Hashable, Sendable {
    case claudeCode
    case appleIntelligence
    case account(Account)

    static let builtIn: [ModelSource] = [.claudeCode, .appleIntelligence]

    /// What the settings file calls it: "claudeCode", "appleIntelligence" or an account's ID.
    var id: String {
        switch self {
        case .claudeCode: "claudeCode"
        case .appleIntelligence: "appleIntelligence"
        case .account(let account): account.id
        }
    }

    var title: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .appleIntelligence: "Apple Intelligence"
        case .account(let account): account.name
        }
    }

    var supportsEffort: Bool {
        switch self {
        case .claudeCode: true
        case .appleIntelligence: false
        case .account(let account): account.kind != .openaiCompatible
        }
    }
}

/// How hard a model thinks before it answers.
enum Effort: String, CaseIterable, Codable, Sendable {
    case low, medium, high, xhigh, max

    var title: String {
        switch self {
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        case .xhigh: "Extra High"
        case .max: "Max"
        }
    }

    /// An SF Symbol whose needle rises with the level.
    var symbol: String {
        switch self {
        case .low: "gauge.with.dots.needle.0percent"
        case .medium: "gauge.with.dots.needle.33percent"
        case .high: "gauge.with.dots.needle.50percent"
        case .xhigh: "gauge.with.dots.needle.67percent"
        case .max: "gauge.with.dots.needle.100percent"
        }
    }
}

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
