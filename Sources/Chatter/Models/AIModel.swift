import Foundation

enum AIModel: String, CaseIterable, Identifiable {
    case gemma4E4B
    case appleIntelligence
    case claudeCodeOpus, claudeCodeSonnet, claudeCodeHaiku
    case claudeOpus, claudeSonnet, claudeHaiku

    /// Where a model runs and how Chatter reaches it.
    enum Source: CaseIterable {
        case thisMac, claudeCode, anthropicAPI

        /// The picker's section header.
        var title: String {
            switch self {
            case .thisMac: "On This Mac"
            case .claudeCode: "Claude Code (your login)"
            case .anthropicAPI: "Anthropic API (API key)"
            }
        }

        /// Shown next to the model's name in the picker's button.
        var shortTitle: String? {
            switch self {
            case .thisMac: nil
            case .claudeCode: "Claude Code"
            case .anthropicAPI: "API"
            }
        }
    }

    var id: String { rawValue }

    var source: Source {
        switch self {
        case .gemma4E4B, .appleIntelligence: .thisMac
        case .claudeCodeOpus, .claudeCodeSonnet, .claudeCodeHaiku: .claudeCode
        case .claudeOpus, .claudeSonnet, .claudeHaiku: .anthropicAPI
        }
    }

    var title: String {
        switch self {
        case .gemma4E4B: "Gemma 4 E4B"
        case .appleIntelligence: "Apple Intelligence"
        case .claudeCodeOpus: "Claude Opus"
        case .claudeCodeSonnet: "Claude Sonnet"
        case .claudeCodeHaiku: "Claude Haiku"
        case .claudeOpus: "Claude Opus 5.5"
        case .claudeSonnet: "Claude Sonnet 5.5"
        case .claudeHaiku: "Claude Haiku 5.5"
        }
    }

    /// The title with its source, where the same name appears under several sources.
    var fullTitle: String {
        source.shortTitle.map { "\(title) · \($0)" } ?? title
    }
}
