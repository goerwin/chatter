import SwiftUI

/// The Shortcuts tab: each command's keys, saved to the settings file's `shortcuts`.
struct ShortcutsSettingsView: View {
    let settings: SettingsStore
    @State private var message: String?

    var body: some View {
        Form {
            Section {
                ForEach(Command.allCases, id: \.title) { command in
                    LabeledContent {
                        HStack(spacing: 6) {
                            ShortcutRecorder(shortcut: settings.config.shortcut(for: command)) { shortcut in
                                set(command, to: shortcut)
                            }
                            Button("Clear", systemImage: "xmark") { set(command, to: Shortcut?.none) }
                                .disabled(settings.config.shortcut(for: command) == nil)
                                .help("No shortcut")
                            Button("Reset", systemImage: "arrow.counterclockwise") { set(command, to: nil) }
                                .disabled(settings.config.shortcuts[command.title] == nil)
                                .help("Back to \(command.defaultShortcut.symbols)")
                        }
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        // The recorder is an AppKit view with no text baseline, which pushed
                        // the name above it and made each row twice as tall.
                        .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 4 }
                    } label: {
                        Text(command.name)
                    }
                    // One line per command, so more fit; the summary shows on hover.
                    .help(command.summary)
                }
            } footer: {
                if let message {
                    Text(message).foregroundStyle(.red)
                } else {
                    Text("Click a shortcut, then press the new keys. Escape cancels.").foregroundStyle(.secondary)
                }
            }
        }
        .formStyle(.grouped)
    }

    /// `nil` goes back to the default; `.some(nil)` removes the shortcut.
    private func set(_ command: Command, to shortcut: Shortcut??) {
        do throws(ConfigError) {
            try settings.update { $0.shortcuts[command.title] = shortcut }
            message = nil
        } catch {
            message = error.message
        }
    }
}
