import Carbon.HIToolbox

/// `NSEvent.keyCode` values by name. Key codes name physical keys, so C is C in any layout.
enum KeyCode {
    static let `return` = UInt16(kVK_Return)
    static let enter = UInt16(kVK_ANSI_KeypadEnter)
    static let tab = UInt16(kVK_Tab)
    static let space = UInt16(kVK_Space)
    static let escape = UInt16(kVK_Escape)
    static let delete = UInt16(kVK_Delete)
    static let forwardDelete = UInt16(kVK_ForwardDelete)
    static let upArrow = UInt16(kVK_UpArrow)
    static let downArrow = UInt16(kVK_DownArrow)
    static let leftArrow = UInt16(kVK_LeftArrow)
    static let rightArrow = UInt16(kVK_RightArrow)
    static let pageUp = UInt16(kVK_PageUp)
    static let pageDown = UInt16(kVK_PageDown)
    static let home = UInt16(kVK_Home)
    static let end = UInt16(kVK_End)
    static let c = UInt16(kVK_ANSI_C)
}
