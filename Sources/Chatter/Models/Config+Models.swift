extension Config {
    /// Edits the account with this ID, if there is one.
    mutating func updateAccount(_ id: String, _ edit: (inout Account) -> Void) {
        guard let index = accounts.firstIndex(where: { $0.id == id }) else { return }
        edit(&accounts[index])
    }

    /// Removes an account with its models, and the default model if it was one of them.
    mutating func removeAccount(_ id: String) {
        accounts.removeAll { $0.id == id }
        models.removeAll { $0.source.id == id }
        if defaultModel?.hasPrefix("\(id):") == true { defaultModel = nil }
    }

    /// Puts a model in the picker, after the others, unless it's there already.
    mutating func addModel(_ entry: ModelEntry) {
        guard !models.contains(where: { $0.key == entry.key }) else { return }
        models.append(entry)
    }

    /// Edits the model with this key, if it's in the picker.
    mutating func updateModel(_ key: String, _ edit: (inout ModelEntry) -> Void) {
        guard let index = models.firstIndex(where: { $0.key == key }) else { return }
        edit(&models[index])
    }

    mutating func removeModel(_ key: String) {
        models.removeAll { $0.key == key }
    }
}

extension SettingsStore {
    /// Removes an account with its models, the default model if it was one of them, and what
    /// this Mac keeps for it: its key, base URL and switch.
    func deleteAccount(_ account: Account, secrets: any SecretStore) throws(ConfigError) {
        try update { $0.removeAccount(account.id) }
        try? secrets.setSecret(nil, for: account.secretName)
        machine.forget(account: account.id)
    }
}
