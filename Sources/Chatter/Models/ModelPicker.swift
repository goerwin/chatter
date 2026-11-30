import AppKit
import SwiftUI

/// A borderless pop-up for the model. Unlike SwiftUI's menus, it can take keyboard focus
/// (Option+Tab), and Space, Return or Down Arrow open it.
struct ModelPicker: NSViewRepresentable {
    @Bindable var settings: ModelSettings

    func makeCoordinator() -> Coordinator { Coordinator(settings: settings) }

    func makeNSView(context: Context) -> ModelPopUpButton {
        let button = ModelPopUpButton(frame: .zero, pullsDown: false)
        button.isBordered = false
        button.font = .systemFont(ofSize: NSFont.systemFontSize)
        button.addItems(withTitles: AIModel.allCases.map(\.title))
        button.target = context.coordinator
        button.action = #selector(Coordinator.choose(_:))
        button.toolTip = "Model used for the next reply"
        button.setAccessibilityLabel("Model")
        return button
    }

    func updateNSView(_ button: ModelPopUpButton, context: Context) {
        context.coordinator.settings = settings
        button.selectItem(at: AIModel.allCases.firstIndex(of: settings.selectedModel) ?? 0)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: ModelPopUpButton, context: Context) -> CGSize? {
        nsView.intrinsicContentSize
    }

    final class Coordinator: NSObject {
        var settings: ModelSettings

        init(settings: ModelSettings) { self.settings = settings }

        @MainActor @objc func choose(_ sender: NSPopUpButton) {
            settings.selectedModel = AIModel.allCases[max(0, sender.indexOfSelectedItem)]
        }
    }
}

final class ModelPopUpButton: NSPopUpButton {
    override var acceptsFirstResponder: Bool { true }
    override var canBecomeKeyView: Bool { true }

    override func keyDown(with event: NSEvent) {
        // 36 Return, 49 Space, 125 Down Arrow.
        if [36, 49, 125].contains(event.keyCode), event.modifierFlags.intersection([.command, .option, .control]).isEmpty {
            performClick(nil)
        } else {
            super.keyDown(with: event)
        }
    }
}
