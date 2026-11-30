import FoundationModels
import SwiftUI

/// Settings › Models: pick a source, then turn on the models you want in the picker.
/// Everything is saved in the settings file's `models`, except the API key (Keychain).
struct ModelsSettingsView: View {
    let settings: SettingsStore
    let secrets: any SecretStore
    @State private var source = ModelSource.claudeCode
    @State private var hovered: ModelSource?

    var body: some View {
        HStack(spacing: 0) {
            List(ModelSource.allCases, id: \.self, selection: $source) { item in
                Label {
                    Text(item.title)
                } icon: {
                    Image(systemName: Self.icon(for: item)).foregroundStyle(.tint)
                }
                    .selectableRow(isSelected: source == item, isHovered: hovered == item) { hovering in
                        if hovering { hovered = item } else if hovered == item { hovered = nil }
                    }
            }
            .listStyle(.sidebar)
            .selectableListStyle()
            .frame(width: 190)
            Divider()
            SourceModelsView(source: source, settings: settings, secrets: secrets)
                .id(source)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        }
    }

    static func icon(for source: ModelSource) -> String {
        switch source {
        case .claudeCode: "terminal"
        case .anthropicAPI: "key"
        case .appleIntelligence: "apple.intelligence"
        case .localServer: "desktopcomputer"
        }
    }
}

private struct SourceModelsView: View {
    let source: ModelSource
    let settings: SettingsStore
    let secrets: any SecretStore
    @State private var catalog: [ModelCatalog.Item] = []
    @State private var isLoading = false
    @State private var message: String?
    @State private var apiKey = ""
    @State private var hasKey = false
    @State private var address = ""
    @State private var customID = ""

    /// The source's models, then any you added by ID that it doesn't list.
    private var items: [ModelCatalog.Item] {
        let added = settings.config.models.filter { $0.source == source }
        let extra = added.filter { entry in !catalog.contains { $0.id == entry.id } }.map { ModelCatalog.Item(id: $0.id, name: $0.name) }
        return catalog + extra
    }

    var body: some View {
        Form {
            Section {
                connection
            } header: {
                Text(source.title)
            } footer: {
                Text(footer).foregroundStyle(.secondary)
            }
            Section("Models") {
                if isLoading {
                    ProgressView().controlSize(.small).frame(maxWidth: .infinity)
                } else if items.isEmpty {
                    Text(emptyText).foregroundStyle(.secondary)
                }
                ForEach(items) { item in ModelRow(item: item, source: source, settings: settings, onError: { message = $0 }) }
                if source == .claudeCode {
                    HStack {
                        TextField("Exact model ID", text: $customID, prompt: Text("claude-opus-5-5"))
                        Button("Add") { add(customID) }
                            .disabled(customID.trimmingCharacters(in: .whitespaces).isEmpty)
                    }
                }
            }
            if let message {
                Text(message).foregroundStyle(.red)
            }
        }
        .formStyle(.grouped)
        .task { await load() }
    }

    @ViewBuilder
    private var connection: some View {
        switch source {
        case .claudeCode:
            LabeledContent("Status", value: ClaudeCodeProvider.installedExecutable.map { "Installed at \($0.path)" } ?? "Not installed")
        case .anthropicAPI:
            SecureField("API key", text: $apiKey, prompt: Text(hasKey ? "Saved in the Keychain" : "sk-ant-..."))
            HStack {
                Spacer()
                if hasKey { Button("Remove Key", role: .destructive) { saveKey(nil) } }
                Button("Save Key") { saveKey(apiKey) }
                    .disabled(apiKey.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        case .appleIntelligence:
            LabeledContent("Status", value: Self.appleStatus)
        case .localServer:
            HStack {
                TextField("Address", text: $address, prompt: Text("http://localhost:11434"))
                Button("Connect") { saveAddress() }
            }
        }
    }

    private var footer: String {
        switch source {
        case .claudeCode: "Uses the account you're signed in to in Claude Code. To sign in, run claude in Terminal, then /login. These names always mean the latest version; add an exact ID for a fixed one."
        case .anthropicAPI: "Pay per use with a key from platform.claude.com. The models below come from the API. The key is kept in your Keychain, never in the settings file."
        case .appleIntelligence: "Runs on this Mac, private and offline."
        case .localServer: "Models you've downloaded in Ollama (port 11434) or LM Studio (port 1234)."
        }
    }

    private var emptyText: String {
        switch source {
        case .anthropicAPI: hasKey ? "No models found for this key." : "Save an API key to see its models."
        case .localServer: "No models found. Start Ollama or LM Studio, then Connect."
        default: "No models."
        }
    }

    static var appleStatus: String {
        switch SystemLanguageModel.default.availability {
        case .available: "Ready"
        case .unavailable(.deviceNotEligible): "This Mac doesn't support Apple Intelligence"
        case .unavailable(.appleIntelligenceNotEnabled): "Turn on Apple Intelligence in System Settings"
        case .unavailable(.modelNotReady): "Still downloading"
        case .unavailable: "Unavailable"
        }
    }

    private func load() async {
        address = settings.config.localServerURL.absoluteString
        hasKey = secrets.secret(AnthropicAPIProvider.apiKeyName) != nil
        message = nil
        switch source {
        case .claudeCode:
            catalog = ModelCatalog.claudeCodeAliases
        case .appleIntelligence:
            catalog = [ModelCatalog.Item(id: "default", name: "Apple Intelligence")]
        case .anthropicAPI:
            guard let key = secrets.secret(AnthropicAPIProvider.apiKeyName) else { catalog = []; return }
            await fetch { try await ModelCatalog.anthropicModels(key: key) }
        case .localServer:
            await fetch { try await ModelCatalog.localModels(baseURL: settings.config.localServerURL) }
        }
    }

    private func fetch(_ list: () async throws -> [ModelCatalog.Item]) async {
        isLoading = true
        defer { isLoading = false }
        do {
            catalog = try await list()
        } catch {
            catalog = []
            message = error.localizedDescription
        }
    }

    private func add(_ id: String) {
        let id = id.trimmingCharacters(in: .whitespaces)
        ModelRow.change(settings, onError: { message = $0 }) { models in
            guard !models.contains(where: { $0["source"] as? String == source.rawValue && $0["id"] as? String == id }) else { return }
            models.append(["source": source.rawValue, "id": id])
        }
        customID = ""
    }

    private func saveKey(_ key: String?) {
        do {
            try secrets.setSecret(key?.trimmingCharacters(in: .whitespacesAndNewlines), for: AnthropicAPIProvider.apiKeyName)
            apiKey = ""
            Task { await load() }
        } catch {
            message = error.localizedDescription
        }
    }

    private func saveAddress() {
        do throws(ConfigError) {
            try settings.change { $0["localServerURL"] = address == Config().localServerURL.absoluteString ? nil : address }
            Task { await load() }
        } catch {
            message = error.message
        }
    }
}

/// One model: whether it's in the picker and, for Claude, its default effort.
private struct ModelRow: View {
    let item: ModelCatalog.Item
    let source: ModelSource
    let settings: SettingsStore
    let onError: (String) -> Void

    private var entry: ModelEntry? { settings.config.models.first { $0.source == source && $0.id == item.id } }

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
                    set: { effort in update { $0["effort"] = effort?.rawValue } }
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
                    Self.change(settings, onError: onError) { models in
                        if on {
                            var added: [String: Any] = ["source": source.rawValue, "id": item.id]
                            if item.name != item.id { added["name"] = item.name }
                            models.append(added)
                        } else {
                            models.removeAll { $0["source"] as? String == source.rawValue && $0["id"] as? String == item.id }
                        }
                    }
                }
            ))
            .labelsHidden()
            .toggleStyle(.switch)
            .controlSize(.small)
        }
    }

    private func update(_ edit: @escaping (inout [String: Any]) -> Void) {
        Self.change(settings, onError: onError) { models in
            guard let index = models.firstIndex(where: { $0["source"] as? String == source.rawValue && $0["id"] as? String == item.id }) else { return }
            edit(&models[index])
        }
    }

    /// Edits the settings file's `models` list.
    static func change(_ settings: SettingsStore, onError: (String) -> Void, _ edit: @escaping (inout [[String: Any]]) -> Void) {
        do throws(ConfigError) {
            try settings.change { values in
                var models = values["models"] as? [[String: Any]] ?? []
                edit(&models)
                values["models"] = models.isEmpty ? nil : models
            }
        } catch {
            onError(error.message)
        }
    }
}
