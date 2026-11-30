import AppKit
import SwiftUI

/// The General tab: layout and accent color, saved to the settings file.
struct GeneralSettingsView: View {
    let settings: SettingsStore
    @State private var message: String?
    @State private var instructions = ""

    var body: some View {
        Form {
            Picker("Layout", selection: Binding(
                get: { settings.config.layout },
                set: { layout in save { $0["layout"] = layout == Config().layout ? nil : layout.rawValue } }
            )) {
                Text("Studio").tag(Config.Layout.studio)
                Text("Inset").tag(Config.Layout.inset)
            }
            .pickerStyle(.menu)

            LabeledContent("Accent color") {
                HStack(spacing: 10) {
                    if settings.config.accentColor == nil {
                        Text("System").foregroundStyle(.secondary)
                    } else if settings.config.accentColor?.light != settings.config.accentColor?.dark {
                        Text("Light and dark").foregroundStyle(.secondary)
                    }
                    ColorPicker("Accent color", selection: Binding(
                        get: { settings.config.accentColor?.color ?? .accentColor },
                        set: { color in save { $0["accentColor"] = Self.hex(color) } }
                    ), supportsOpacity: false)
                    .labelsHidden()
                    if settings.config.accentColor != nil {
                        Button("Use System") { save { $0["accentColor"] = nil } }
                    }
                }
            }

            Section {
                TextEditor(text: $instructions)
                    .font(.body)
                    .frame(minHeight: 90)
                    .scrollContentBackground(.hidden)
                    .accessibilityLabel("Instructions")
                HStack {
                    Spacer()
                    Button("Save") {
                        let text = instructions.trimmingCharacters(in: .whitespacesAndNewlines)
                        save { $0["instructions"] = text.isEmpty ? nil : text }
                    }
                    .disabled(instructions.trimmingCharacters(in: .whitespacesAndNewlines) == (settings.config.instructions ?? ""))
                }
            } header: {
                Text("Instructions")
            } footer: {
                Text("Sent to every model in every chat, like \u{201C}Keep answers short\u{201D}. Chatter also always asks models to write file paths in backticks, so they open when clicked.")
                    .foregroundStyle(.secondary)
            }

            if let message {
                Text(message).foregroundStyle(.red)
            }
        }
        .formStyle(.grouped)
        .onAppear { instructions = settings.config.instructions ?? "" }
    }

    private func save(_ edit: (inout [String: Any]) -> Void) {
        do throws(ConfigError) {
            try settings.change(edit)
            message = nil
        } catch {
            message = error.message
        }
    }

    /// "#rrggbb" in sRGB.
    static func hex(_ color: Color) -> String? {
        guard let rgb = NSColor(color).usingColorSpace(.sRGB) else { return nil }
        let channels = [rgb.redComponent, rgb.greenComponent, rgb.blueComponent].map { Int(($0 * 255).rounded()) }
        return "#" + channels.map { String(format: "%02x", min(255, max(0, $0))) }.joined()
    }
}
