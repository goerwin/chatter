import AppKit

/// ⌘C with no text selected copies the open chat's last reply as readable text, and ⌘⇧C
/// copies its Markdown, so a result is one keystroke away. With text selected, ⌘C copies
/// it as usual.
@MainActor
enum CopyLastReply {
    static func install(model: ChatsModel, toaster: Toaster, pasteboard: NSPasteboard = .general) -> Any {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let modifiers = event.modifierFlags.intersection([.command, .control, .option, .shift])
            // Only in the chat window (the one with the composer).
            let asMarkdown = modifiers == [.command, .shift]
            guard event.keyCode == KeyCode.c, modifiers == .command || asMarkdown, let window = event.window,
                  window.contentView?.firstDescendant(where: { $0.identifier == ComposerInput.identifier }) != nil else { return event }
            if let text = window.firstResponder as? NSTextView, text.selectedRange().length > 0 { return event }
            guard let reply = model.lastReply else { return event }
            MessageCopy.copy(reply, asMarkdown: asMarkdown, to: pasteboard)
            toaster.show(asMarkdown ? "Copied last reply as Markdown" : "Copied last reply")
            return nil
        }!
    }
}
