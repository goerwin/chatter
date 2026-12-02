import SwiftUI

/// Settings › Models: pick a source (a built-in one or an account), then turn on the models
/// you want in the picker. Each source's switch, an account's base URL and its key are for this
/// Mac only; everything else is saved in the settings file.
struct ModelsSettingsView: View {
    let settings: SettingsStore
    let secrets: any SecretStore
    @State private var selected = ModelSource.claudeCode.id
    @State private var hovered: String?
    @State private var isAdding = false

    private var accounts: [ModelSource] { settings.accounts.map(ModelSource.account) }
    private var source: ModelSource { (ModelSource.builtIn + accounts).first { $0.id == selected } ?? .claudeCode }

    var body: some View {
        HStack(spacing: 0) {
            VStack(spacing: 0) {
                List(selection: $selected) {
                    Section("Built In") { ForEach(ModelSource.builtIn, id: \.id, content: row) }
                    if !accounts.isEmpty {
                        Section("Accounts") { ForEach(accounts, id: \.id, content: row) }
                    }
                }
                .listStyle(.sidebar)
                .selectableListStyle()
                Button { isAdding = true } label: { Label("Add Account…", systemImage: "plus") }
                    .buttonStyle(.borderless)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(width: 230)
            Divider()
            SourceModelsView(source: source, settings: settings, secrets: secrets) { selected = ModelSource.claudeCode.id }
                .id(source)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
        .sheet(isPresented: $isAdding) {
            AddAccountSheet(settings: settings, secrets: secrets) { selected = $0 }
        }
    }

    private func row(_ item: ModelSource) -> some View {
        let isOn = settings.machine.isOn(item)
        return HStack {
            Label {
                Text(item.title)
            } icon: {
                Image(systemName: Self.icon(for: item)).foregroundStyle(.tint)
            }
            .opacity(isOn ? 1 : 0.45)
            Spacer(minLength: 4)
            Toggle("Use \(item.title) on this Mac", isOn: Binding(
                get: { isOn },
                set: { settings.machine.setOn($0, source: item.id) }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.mini)
            .help("Off: its models leave the picker on this Mac. Other Macs keep their own choice.")
        }
        .tag(item.id)
        .selectableRow(isSelected: selected == item.id, isHovered: hovered == item.id) { hovering in
            if hovering { hovered = item.id } else if hovered == item.id { hovered = nil }
        }
    }

    static func icon(for source: ModelSource) -> String {
        switch source {
        case .claudeCode: "terminal"
        case .codex: "chevron.left.forwardslash.chevron.right"
        case .appleIntelligence: "apple.intelligence"
        case .account(let account):
            switch account.kind {
            case .anthropic, .openai: "key"
            case .openaiCompatible: "server.rack"
            }
        }
    }
}

private struct SourceModelsView: View {
    let source: ModelSource
    let settings: SettingsStore
    let secrets: any SecretStore
    let onDeleted: () -> Void
    @State private var catalog: [ModelCatalog.Item] = []
    @State private var isLoading = false
    @State private var message: String?
    @State private var hasKey = false
    @State private var connection = AccountSection.Connection.checking
    @State private var customID = ""
    @State private var search = ""

    /// Long lists get a search field.
    private static let searchThreshold = 10

    /// The source's models, then any you added by ID that it doesn't list.
    private var items: [ModelCatalog.Item] {
        let added = settings.config.models.filter { $0.source.id == source.id }
        let extra = added.filter { entry in !catalog.contains { $0.id == entry.id } }.map { ModelCatalog.Item(id: $0.id, name: $0.name) }
        return catalog + extra
    }

    var body: some View {
        Form {
            switch source {
            case .account(let account):
                AccountSection(
                    account: account, settings: settings, secrets: secrets, hasKey: $hasKey, connection: connection,
                    onError: { message = $0 }
                ) {
                    Task { await load() }
                }
            default:
                Section {
                    LabeledContent("Status", value: status)
                } header: {
                    Text(settings.machine.isOn(source) ? source.title : "\(source.title) - Off on this Mac")
                } footer: {
                    Text(footer).foregroundStyle(.secondary)
                }
            }
            Section("Models") {
                if isLoading {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity)
                } else if items.isEmpty {
                    Text(emptyText).foregroundStyle(.secondary)
                }
                let shown = items.count > Self.searchThreshold ? items.filter { $0.matches(search) } : items
                if items.count > Self.searchThreshold {
                    ModelSearchField(text: $search)
                    if shown.isEmpty {
                        Text("No models match \u{201C}\(search)\u{201D}.").foregroundStyle(.secondary)
                    }
                }
                ForEach(shown) { item in ModelRow(item: item, source: source, settings: settings, onError: { message = $0 }) }
                if source != .appleIntelligence {
                    HStack {
                        TextField("Exact model ID", text: $customID, prompt: Text(idExample))
                        Button("Add") { add(customID) }
                            .disabled(customID.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            if let message {
                Text(message).foregroundStyle(.red)
            }
            if case .account(let account) = source {
                DeleteAccountSection(account: account, settings: settings, secrets: secrets, onError: { message = $0 }, onDeleted: onDeleted)
            }
        }
        .formStyle(.grouped)
        .task { await load() }
    }

    private var status: String {
        switch source {
        case .claudeCode: ClaudeCodeProvider.installedExecutable.map { "Installed at \($0.path)" } ?? "Not installed"
        case .codex: CodexProvider.installedExecutable.map { "Installed at \($0.path)" } ?? "Not installed"
        default: FoundationModelsProvider.unavailableReason ?? "Ready"
        }
    }

    private var footer: String {
        switch source {
        case .claudeCode: "Uses the account you're signed in to in Claude Code. To sign in, run claude in Terminal, then /login. These names always mean the latest version; add an exact ID for a fixed one."
        case .codex: "Uses the ChatGPT account you're signed in to in Codex, including free plans. To sign in, run codex in Terminal, then choose Sign in with ChatGPT."
        default: "Runs on this Mac, private and offline."
        }
    }

    private var idExample: String {
        if source == .codex { return "gpt-5.6-luna" }
        guard case .account(let account) = source else { return "claude-opus-5-5" }
        return switch account.kind {
        case .anthropic: "claude-opus-5-5"
        case .openai: "gpt-5.5"
        case .openaiCompatible: "qwen3:8b"
        }
    }

    private var emptyText: String {
        guard case .account(let account) = source else { return "No models." }
        if account.kind != .openaiCompatible, !hasKey { return "Save an API key to see its models." }
        return account.kind == .openaiCompatible ? "No models found. Start the server, or check its address." : "No models found for this key."
    }

    private func load() async {
        message = nil
        switch source {
        case .claudeCode:
            catalog = ModelCatalog.claudeCodeAliases
        case .codex:
            isLoading = true
            defer { isLoading = false }
            do {
                catalog = try await ModelCatalog.codexModels()
            } catch {
                catalog = []
                message = error.localizedDescription
            }
        case .appleIntelligence:
            catalog = [ModelCatalog.Item(id: "default", name: "Apple Intelligence")]
        case .account(let account):
            let key = secrets.secret(account.secretName)
            hasKey = key != nil
            guard key != nil || account.kind == .openaiCompatible else {
                catalog = []
                connection = .needsKey
                return
            }
            isLoading = true
            connection = .checking
            defer { isLoading = false }
            do {
                catalog = try await ModelCatalog.models(for: account, key: key)
                connection = .connected(models: catalog.count)
            } catch {
                catalog = []
                connection = .failed
                message = error.localizedDescription
            }
        }
    }

    private func add(_ id: String) {
        let id = id.trimmingCharacters(in: .whitespaces)
        do throws(ConfigError) {
            try settings.update { $0.addModel(ModelEntry(source: source, id: id, name: id)) }
            customID = ""
        } catch {
            message = error.message
        }
    }
}

private struct ModelSearchField: View {
    @Binding var text: String

    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search models", text: $text, prompt: Text("Search by name or ID"))
                .labelsHidden()
                .textFieldStyle(.plain)
                .onExitCommand { text = "" }
            if !text.isEmpty {
                Button("Clear Search", systemImage: "xmark.circle.fill") { text = "" }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help("Clear Search")
            }
        }
    }
}

/// One model: whether it's in the picker and, for models that take one, its default effort.
private struct ModelRow: View {
    let item: ModelCatalog.Item
    let source: ModelSource
    let settings: SettingsStore
    let onError: (String) -> Void

    private var key: String { ModelEntry(source: source, id: item.id, name: item.name).key }
    private var entry: ModelEntry? { settings.config.models.first { $0.key == key } }

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 1) {
                Text(item.name)
                if item.name != item.id {
                    Text(item.id).font(.caption.monospaced()).foregroundStyle(.secondary)
                }
            }
            Spacer()
            if source.supportsEffort, let entry {
                Picker("Default effort", selection: Binding(
                    get: { entry.effort },
                    set: { effort in save { $0.updateModel(key) { $0.effort = effort } } }
                )) {
                    Text("Default").tag(Effort?.none)
                    ForEach(Effort.allCases, id: \.self) { Text($0.title).tag(Effort?.some($0)) }
                }
                .labelsHidden()
                .fixedSize()
                .help("Default effort for this model")
            }
            Toggle("Show in the picker", isOn: Binding(
                get: { entry != nil },
                set: { on in
                    save { config in
                        if on {
                            config.addModel(ModelEntry(source: source, id: item.id, name: item.name))
                        } else {
                            config.removeModel(key)
                        }
                    }
                }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
        }
    }

    private func save(_ edit: (inout Config) -> Void) {
        do throws(ConfigError) {
            try settings.update(edit)
        } catch {
            onError(error.message)
        }
    }
}
