import AppKit
import SwiftUI

/// A box that shows a shortcut and records a new one: click it, then press the keys.
/// Escape cancels. While recording it gets keys before the menus, so ⌘N records ⌘N.
struct ShortcutRecorder: NSViewRepresentable {
    let shortcut: Shortcut?
    /// Records as soon as it's shown, for a new shortcut.
    var startsRecording = false
    /// Recording ended without new keys.
    var onCancel: () -> Void = {}
    let onRecord: (Shortcut) -> Void

    func makeNSView(context: Context) -> RecorderView {
        let view = RecorderView()
        view.setAccessibilityRole(.button)
        view.startsRecording = startsRecording
        return view
    }

    func updateNSView(_ view: RecorderView, context: Context) {
        view.shortcut = shortcut
        view.onRecord = onRecord
        view.onCancel = onCancel
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: RecorderView, context: Context) -> CGSize? {
        CGSize(width: 120, height: 24)
    }

    final class RecorderView: NSView {
        var shortcut: Shortcut? { didSet { refresh() } }
        var onRecord: (Shortcut) -> Void = { _ in }
        var onCancel: () -> Void = {}
        var startsRecording = false
        private let label = NSTextField(labelWithString: "")
        private var isRecording = false { didSet { refresh() } }

        override init(frame: NSRect) {
            super.init(frame: frame)
            wantsLayer = true
            layer?.cornerRadius = 7
            layer?.borderWidth = 1
            label.alignment = .center
            label.font = .systemFont(ofSize: 12, weight: .medium)
            label.translatesAutoresizingMaskIntoConstraints = false
            addSubview(label)
            NSLayoutConstraint.activate([
                label.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
                label.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -6),
                label.centerYAnchor.constraint(equalTo: centerYAnchor),
            ])
            refresh()
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

        override var acceptsFirstResponder: Bool { true }
        override var canBecomeKeyView: Bool { true }

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard startsRecording, window != nil else { return }
            startsRecording = false
            DispatchQueue.main.async { [weak self] in self?.window?.makeFirstResponder(self) }
        }

        override func mouseDown(with event: NSEvent) {
            window?.makeFirstResponder(self)
        }

        override func becomeFirstResponder() -> Bool {
            isRecording = true
            return true
        }

        override func resignFirstResponder() -> Bool {
            if isRecording {
                isRecording = false
                onCancel()
            }
            return true
        }

        override func performKeyEquivalent(with event: NSEvent) -> Bool {
            guard isRecording, window?.firstResponder === self else { return super.performKeyEquivalent(with: event) }
            keyDown(with: event)
            return true
        }

        override func keyDown(with event: NSEvent) {
            guard isRecording else { return super.keyDown(with: event) }
            if event.keyCode == KeyCode.escape, event.modifierFlags.intersection([.command, .control, .option]).isEmpty {
                window?.makeFirstResponder(nil)
                return
            }
            guard let recorded = Shortcut(event: event) else {
                NSSound.beep()
                return
            }
            isRecording = false
            window?.makeFirstResponder(nil)
            onRecord(recorded)
        }

        override func viewDidChangeEffectiveAppearance() {
            super.viewDidChangeEffectiveAppearance()
            refresh()
        }

        private func refresh() {
            label.stringValue = isRecording ? "Press keys…" : shortcut?.symbols ?? "None"
            label.textColor = isRecording || shortcut == nil ? .secondaryLabelColor : .labelColor
            effectiveAppearance.performAsCurrentDrawingAppearance {
                layer?.borderColor = (isRecording ? NSColor.controlAccentColor : NSColor.separatorColor).cgColor
                layer?.backgroundColor = NSColor.controlBackgroundColor.cgColor
            }
            setAccessibilityLabel(isRecording ? "Recording shortcut" : "Shortcut \(shortcut?.symbols ?? "none")")
        }
    }
}
