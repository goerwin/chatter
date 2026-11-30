import AppKit
import SwiftUI

/// A chat's own instructions, above its messages: collapsed to one line, and expandable to
/// the full text, which scrolls past a few lines. Tab reaches it; Return or Space expands it.
struct InstructionsStrip: View {
    static let identifier = NSUserInterfaceItemIdentifier("instructions")
    private static let maxHeight: CGFloat = 180

    let text: String
    @State private var isExpanded = false
    @State private var isKeyboardFocused = false
    @Environment(\.accent) private var accent

    /// The first line with words in it, skipping lines that are only a tag ("<task>") and
    /// Markdown heading marks ("# Fix Grammar").
    private var firstLine: String {
        let lines = text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces) }
        let line = lines.first { !$0.isEmpty && $0.range(of: #"^</?[\w.-]+>$"#, options: .regularExpression) == nil } ?? ""
        return line.drop { $0 == "#" }.trimmingCharacters(in: .whitespaces)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Button { isExpanded.toggle() } label: {
                HStack(spacing: 7) {
                    Image(systemName: "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.tertiary)
                        .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    Image(systemName: "text.alignleft")
                        .font(.caption)
                        .foregroundStyle(.tint)
                    Text("Instructions")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                    Text(firstLine)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                        .opacity(isExpanded ? 0 : 1)
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHidden(true)
            if isExpanded {
                Divider().padding(.vertical, 8)
                ViewThatFits(in: .vertical) {
                    body(of: text)
                    ScrollView { body(of: text) }
                }
                .frame(maxHeight: Self.maxHeight)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(Color(Palette.surface), in: .rect(cornerRadius: 10))
        .overlay {
            if isKeyboardFocused {
                RoundedRectangle(cornerRadius: 10).strokeBorder(Color(accent ?? .controlAccentColor), lineWidth: 2)
            }
        }
        .background {
            KeyArea(isExpanded: isExpanded, onFocusChange: { isKeyboardFocused = $0 }) { isExpanded.toggle() }
        }
    }

    private func body(of text: String) -> some View {
        Text(text)
            .font(.callout)
            .foregroundStyle(.secondary)
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The strip's place in the keyboard focus, and what VoiceOver reads.
    private struct KeyArea: NSViewRepresentable {
        let isExpanded: Bool
        let onFocusChange: (Bool) -> Void
        let onToggle: () -> Void

        func makeNSView(context: Context) -> KeyView {
            let view = KeyView()
            view.identifier = InstructionsStrip.identifier
            view.setAccessibilityElement(true)
            view.setAccessibilityRole(.disclosureTriangle)
            view.setAccessibilityLabel("Instructions")
            return view
        }

        func updateNSView(_ view: KeyView, context: Context) {
            view.onFocusChange = onFocusChange
            view.onToggle = onToggle
            view.setAccessibilityValue(isExpanded ? 1 : 0)
        }

        final class KeyView: NSView {
            var onFocusChange: (Bool) -> Void = { _ in }
            var onToggle: () -> Void = {}

            override var acceptsFirstResponder: Bool { true }
            override func becomeFirstResponder() -> Bool { onFocusChange(true); return true }
            override func resignFirstResponder() -> Bool { onFocusChange(false); return true }
            override func accessibilityPerformPress() -> Bool { onToggle(); return true }

            override func keyDown(with event: NSEvent) {
                let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
                // Return, Enter and Space.
                if [36, 76, 49].contains(event.keyCode), modifiers.isEmpty { onToggle() } else { super.keyDown(with: event) }
            }
        }
    }
}
