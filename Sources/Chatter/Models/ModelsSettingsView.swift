import SwiftUI

/// The Models tab of Settings: how Chatter reaches Claude.
struct ModelsSettingsView: View {
    let secrets: any SecretStore
    @State private var apiKey = ""
    @State private var hasKey = false
    @State private var message: String?

    var body: some View {
        Form {
            Section {
                SecureField("API key", text: $apiKey, prompt: Text(hasKey ? "Saved in the Keychain" : "sk-ant-..."))
                HStack {
                    if let message {
                        Text(message).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if hasKey {
                        Button("Remove", role: .destructive) { save(nil) }
                    }
                    Button("Save") { save(apiKey) }
                        .disabled(apiKey.trimmingCharacters(in: .whitespaces).isEmpty)
                        .keyboardShortcut(.defaultAction)
                }
            } header: {
                Text("Anthropic API")
            } footer: {
                Text("For the API models. Create a key at platform.claude.com. It's stored in your Keychain, never in the settings file.")
                    .foregroundStyle(.secondary)
            }
            Section {
                LabeledContent("Status") {
                    if let path = ClaudeCodeProvider.installedExecutable?.path {
                        Text("Installed at \(path)").textSelection(.enabled)
                    } else {
                        Text("Not installed")
                    }
                }
            } header: {
                Text("Claude Code")
            } footer: {
                Text("The Claude Code models use the account you're signed in to in Claude Code. To sign in, run claude in Terminal, then /login.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { hasKey = secrets.secret(AnthropicAPIProvider.apiKeyName) != nil }
    }

    private func save(_ key: String?) {
        do {
            try secrets.setSecret(key?.trimmingCharacters(in: .whitespacesAndNewlines), for: AnthropicAPIProvider.apiKeyName)
            hasKey = key != nil
            apiKey = ""
            message = key == nil ? "Removed." : "Saved."
        } catch {
            message = error.localizedDescription
        }
    }
}
