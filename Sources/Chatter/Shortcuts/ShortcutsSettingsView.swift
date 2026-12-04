import SwiftUI

/// The Shortcuts tab: each command's keys, saved to the settings file's `shortcuts`.
struct ShortcutsSettingsView: View {
    let settings: SettingsStore
    @State private var message: String?
    /// The command getting a new shortcut, while you press its keys.
    @State private var adding: Command?

    var body: some View {
        Form {
            Section {
                ForEach(Command.allCases, id: \.title) { command in
                    LabeledContent {
                        let shortcuts = settings.config.shortcuts(for: command)
                        HStack(spacing: 6) {
                            ForEach(Array(shortcuts.enumerated()), id: \.offset) { index, shortcut in
                                ShortcutRecorder(shortcut: shortcut) { set(command, to: replacing(shortcuts, at: index, with: $0)) }
                            }
                            if adding == command {
                                ShortcutRecorder(shortcut: nil, startsRecording: true) {
                                    adding = nil
                                } onRecord: {
                                    adding = nil
                                    set(command, to: shortcuts + [$0])
                                }
                            } else if shortcuts.isEmpty {
                                ShortcutRecorder(shortcut: nil) { set(command, to: [$0]) }
                            }
                            Button("Add Shortcut", systemImage: "plus") { adding = command }
                                .disabled(shortcuts.isEmpty || adding == command)
                                .help("Another shortcut for \(command.name)")
                            Button("Clear", systemImage: "xmark") { set(command, to: []) }
                                .disabled(shortcuts.isEmpty)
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

    /// The list with `new` in place of the shortcut at `index`, once.
    private func replacing(_ shortcuts: [Shortcut], at index: Int, with new: Shortcut) -> [Shortcut] {
        var list = shortcuts
        list[index] = new
        return list.enumerated().filter { $0.element != new || $0.offset == index }.map(\.element)
    }

    /// `nil` goes back to the default; `[]` removes the shortcuts.
    private func set(_ command: Command, to shortcuts: [Shortcut]?) {
        do throws(ConfigError) {
            try settings.update { $0.shortcuts[command.title] = shortcuts }
            message = nil
        } catch {
            message = error.message
        }
    }
}
