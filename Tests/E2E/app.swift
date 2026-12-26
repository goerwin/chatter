// Reads or quits a running app, for e2e.py. Reading needs Accessibility permission.
// Usage: app <bundle ID> pids|text|quit
import AppKit

let apps = NSRunningApplication.runningApplications(withBundleIdentifier: CommandLine.arguments[1])

func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    AXUIElementCopyAttributeValue(element, name as CFString, &value)
    return value
}

/// Prints the element's texts, then those of everything inside it.
func printTexts(in element: AXUIElement) {
    for name in [kAXTitleAttribute, kAXDescriptionAttribute, kAXValueAttribute] {
        if let text = attribute(element, name) as? String, !text.isEmpty { print(text) }
    }
    for child in attribute(element, kAXChildrenAttribute) as? [AXUIElement] ?? [] { printTexts(in: child) }
}

switch CommandLine.arguments[2] {
case "pids": apps.forEach { print($0.processIdentifier) }
case "text":
    for app in apps {
        let windows = attribute(AXUIElementCreateApplication(app.processIdentifier), kAXWindowsAttribute)
        (windows as? [AXUIElement] ?? []).forEach(printTexts)
    }
case "quit": apps.forEach { $0.terminate() }
default: exit(2)
}
