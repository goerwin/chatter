import SwiftUI

/// An account's name, address and key, in Settings › Models.
struct AccountSection: View {
    let account: Account
    let settings: SettingsStore
    let secrets: any SecretStore
    @Binding var hasKey: Bool
    let connection: Connection
    let onError: (String) -> Void
    /// The key or address changed, so the model list may too.
    let onChange: () -> Void
    @State private var name = ""
    @State private var address = ""
    @State private var apiKey = ""
    @FocusState private var focusedField: Field?

    private enum Field { case name, address }

    /// Whether the account's address and key work, from listing its models.
    enum Connection: Equatable {
        case checking, needsKey, failed
        case connected(models: Int)
    }

    var body: some View {
        Section {
            LabeledContent("Type", value: account.kind.title)
            // Name and Base URL save on Return, or when you leave the field.
            TextField("Name", text: $name)
                .focused($focusedField, equals: .name)
                .onSubmit(saveName)
            TextField("Base URL", text: $address, prompt: Text(account.kind.defaultBaseURL.absoluteString))
                .focused($focusedField, equals: .address)
                .onSubmit(saveAddress)
            HStack {
                SecureField("API key", text: $apiKey, prompt: Text(hasKey ? "Saved in the Keychain" : keyPrompt))
                if hasKey { Button("Remove", role: .destructive) { saveKey(nil) } }
                Button("Save") { saveKey(apiKey) }
                    .disabled(apiKey.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            LabeledContent("Connection") {
                HStack {
                    connectionStatus.fixedSize()
                    Button("Test", action: onChange)
                        .disabled(connection == .checking || connection == .needsKey)
                }
            }
            if account.kind == .anthropic {
                Picker("Send key as", selection: Binding(
                    get: { account.keyHeader },
                    set: { header in save { $0["keyHeader"] = header == .apiKey ? nil : header.rawValue } }
                )) {
                    ForEach(Account.KeyHeader.allCases, id: \.self) { Text($0.title).tag($0) }
                }
            }
        } header: {
            Text(settings.machine.isOn(.account(account)) ? account.name : "\(account.name) - Off on this Mac")
        } footer: {
            Text(footer).foregroundStyle(.secondary)
        }
        .onAppear {
            name = account.name
            address = account.baseURL?.absoluteString ?? ""
        }
        .onChange(of: focusedField) { left, _ in
            if left == .name { saveName() }
            if left == .address { saveAddress() }
        }
    }

    @ViewBuilder
    private var connectionStatus: some View {
        switch connection {
        case .checking: Text("Checking…").foregroundStyle(.secondary)
        case .needsKey: Text("Needs an API key").foregroundStyle(.secondary)
        case .failed: Label("Failed", systemImage: "xmark.circle.fill").foregroundStyle(.red)
        case .connected(let count):
            Label("Connected · \(count) model\(count == 1 ? "" : "s")", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
        }
    }

    private var keyPrompt: String {
        switch account.kind {
        case .anthropic: "sk-ant-..."
        case .openai: "sk-..."
        case .openaiCompatible: "Optional"
        }
    }

    private var footer: String {
        let kind = switch account.kind {
        case .anthropic: "The Anthropic API or a gateway that serves it. Gateways often want the key as Bearer."
        case .openai: "OpenAI's Responses API or a gateway that serves it."
        case .openaiCompatible: "Ollama (port 11434), LM Studio (port 1234) or any Chat Completions server."
        }
        return kind + " Base URL and key are for this Mac only."
    }

    private func saveName() {
        let trimmed = name.trimmingCharacters(in: .whitespaces)
        guard trimmed != account.name else { return }
        save { $0["name"] = trimmed }
    }

    private func saveAddress() {
        let text = address.trimmingCharacters(in: .whitespaces)
        let url = Account.baseURL(from: text)
        guard text.isEmpty || url != nil else {
            onError("The base URL must be a web address, like \(account.kind.defaultBaseURL.absoluteString).")
            return
        }
        guard url != account.baseURL else { return }
        settings.machine.setBaseURL(url, forAccount: account.id)
    }

    private func saveKey(_ key: String?) {
        do {
            try secrets.setSecret(key?.trimmingCharacters(in: .whitespacesAndNewlines), for: account.secretName)
            apiKey = ""
            onChange()
        } catch {
            onError(error.localizedDescription)
        }
    }

    private func save(_ edit: @escaping (inout [String: Any]) -> Void) {
        let id = account.id
        Self.changeAccounts(settings, onError: onError) { accounts in
            guard let index = accounts.firstIndex(where: { $0["id"] as? String == id }) else { return }
            edit(&accounts[index])
        }
    }

    /// Edits the settings file's `accounts` list.
    static func changeAccounts(_ settings: SettingsStore, onError: (String) -> Void, _ edit: @escaping (inout [[String: Any]]) -> Void) {
        do throws(ConfigError) {
            try settings.change { values in
                var accounts = values["accounts"] as? [[String: Any]] ?? []
                edit(&accounts)
                values["accounts"] = accounts.isEmpty ? nil : accounts
            }
        } catch {
            onError(error.message)
        }
    }
}

/// Deletes an account with its models and key, after asking.
struct DeleteAccountSection: View {
    let account: Account
    let settings: SettingsStore
    let secrets: any SecretStore
    let onError: (String) -> Void
    let onDeleted: () -> Void
    @State private var isConfirming = false

    var body: some View {
        Section {
            HStack {
                Spacer()
                Button("Delete Account…", role: .destructive) { isConfirming = true }
            }
        }
        .confirmationDialog("Delete \(account.name)?", isPresented: $isConfirming) {
            Button("Delete", role: .destructive, action: delete)
        } message: {
            Text("Its models leave the picker and its API key is removed from the Keychain.")
        }
    }

    private func delete() {
        do throws(ConfigError) {
            try settings.deleteAccount(account, secrets: secrets)
            onDeleted()
        } catch {
            onError(error.message)
        }
    }
}

extension SettingsStore {
    /// Removes an account with its models, the default model if it was one of them, and what
    /// this Mac keeps for it: its key, base URL and switch.
    func deleteAccount(_ account: Account, secrets: any SecretStore) throws(ConfigError) {
        let id = account.id
        try change { values in
            var accounts = values["accounts"] as? [[String: Any]] ?? []
            accounts.removeAll { $0["id"] as? String == id }
            values["accounts"] = accounts.isEmpty ? nil : accounts
            var models = values["models"] as? [[String: Any]] ?? []
            models.removeAll { $0["source"] as? String == id }
            values["models"] = models.isEmpty ? nil : models
            if (values["defaultModel"] as? String)?.hasPrefix("\(id):") == true { values["defaultModel"] = nil }
        }
        try? secrets.setSecret(nil, for: account.secretName)
        machine.forget(account: id)
    }
}

/// Adds an account: its type, name, address and key.
struct AddAccountSheet: View {
    let settings: SettingsStore
    let secrets: any SecretStore
    /// Gets the new account's ID.
    let onAdd: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var kind = Account.Kind.anthropic
    @State private var name = ""
    @State private var address = ""
    @State private var apiKey = ""
    @State private var keyHeader = Account.KeyHeader.apiKey
    @State private var message: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Add Account").font(.headline)
            Picker("Type", selection: $kind) {
                ForEach(Account.Kind.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Form {
                TextField("Name", text: $name, prompt: Text(kind == .openaiCompatible ? "Local server" : "Work"))
                TextField("Base URL", text: $address, prompt: Text(kind.defaultBaseURL.absoluteString))
                SecureField("API key", text: $apiKey, prompt: Text(kind == .openaiCompatible ? "Optional" : "Required"))
                if kind == .anthropic {
                    Picker("Send key as", selection: $keyHeader) {
                        ForEach(Account.KeyHeader.allCases, id: \.self) { Text($0.title).tag($0) }
                    }
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)
            Text("Leave Base URL empty for \(kind.defaultBaseURL.absoluteString). The base URL and key are for this Mac only.")
                .font(.callout)
                .foregroundStyle(.secondary)
            if let message {
                Text(message).foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Add", action: add)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!canAdd)
            }
        }
        .padding(20)
        .frame(width: 460)
    }

    /// A name, and a key unless local servers, which take none.
    private var canAdd: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
            && (kind == .openaiCompatible || !apiKey.trimmingCharacters(in: .whitespaces).isEmpty)
    }

    private func add() {
        let name = name.trimmingCharacters(in: .whitespaces)
        let text = address.trimmingCharacters(in: .whitespaces)
        let url = Account.baseURL(from: text)
        guard text.isEmpty || url != nil else {
            message = "The base URL must be a web address, like \(kind.defaultBaseURL.absoluteString)."
            return
        }
        let id = Account.makeID(from: name, taken: Set(settings.config.accounts.map(\.id)))
        var account: [String: Any] = ["id": id, "name": name, "type": kind.rawValue]
        if kind == .anthropic, keyHeader != .apiKey { account["keyHeader"] = keyHeader.rawValue }
        var failed = false
        AccountSection.changeAccounts(settings, onError: { failed = true; message = $0 }) { $0.append(account) }
        guard !failed else { return }
        settings.machine.setBaseURL(url, forAccount: id)
        do {
            try secrets.setSecret(apiKey.trimmingCharacters(in: .whitespacesAndNewlines), for: Account(id: id, name: name, kind: kind).secretName)
        } catch {
            message = error.localizedDescription
            return
        }
        onAdd(id)
        dismiss()
    }
}
