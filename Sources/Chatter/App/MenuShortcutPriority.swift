import AppKit

/// macOS only checks the menus for shortcuts with Command before a focused control gets the
/// key, so Option+L would type "¬" in the composer. This offers Option and Control shortcuts
/// to the menus first, anywhere in the app. Keys no menu item uses still type as usual.
enum MenuShortcutPriority {
    @MainActor
    static func install() -> Any {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            let modifiers = event.modifierFlags.intersection([.command, .control, .option])
            guard !modifiers.isDisjoint(with: [.option, .control]), !modifiers.contains(.command),
                  !(event.window?.firstResponder is ShortcutRecorder.RecorderView) else { return event }
            return NSApp.mainMenu?.performKeyEquivalent(with: event) == true ? nil : event
        }!
    }
}
