import Foundation

/// Where a model comes from.
enum ModelSource: String, CaseIterable, Sendable {
    case claudeCode, anthropicAPI, appleIntelligence, localServer

    var title: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .anthropicAPI: "Anthropic API"
        case .appleIntelligence: "Apple Intelligence"
        case .localServer: "Local Server"
        }
    }

    /// Only Claude models take an effort level.
    var supportsEffort: Bool { self == .claudeCode || self == .anthropicAPI }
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
    var key: String { "\(source.rawValue):\(id)" }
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
