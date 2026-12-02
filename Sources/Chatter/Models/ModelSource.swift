/// Where a model comes from: one of the built-in sources, or an account you added.
enum ModelSource: Hashable, Sendable {
    case claudeCode
    case codex
    case appleIntelligence
    case account(Account)

    static let builtIn: [ModelSource] = [.claudeCode, .codex, .appleIntelligence]

    /// What the settings file calls it: "claudeCode", "codex", "appleIntelligence" or an account's ID.
    var id: String {
        switch self {
        case .claudeCode: "claudeCode"
        case .codex: "codex"
        case .appleIntelligence: "appleIntelligence"
        case .account(let account): account.id
        }
    }

    var title: String {
        switch self {
        case .claudeCode: "Claude Code"
        case .codex: "Codex"
        case .appleIntelligence: "Apple Intelligence"
        case .account(let account): account.name
        }
    }

    var supportsEffort: Bool {
        switch self {
        case .claudeCode, .codex: true
        case .appleIntelligence: false
        case .account(let account): account.kind != .openaiCompatible
        }
    }
}
