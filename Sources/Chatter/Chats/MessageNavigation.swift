import CoreGraphics
import Foundation

/// What a message offers to the keyboard (Tab inside a focused message), in order.
enum MessageAction: Equatable {
    case copy, copyMarkdown, copyCode(Int)

    static func all(for message: ChatMessage) -> [MessageAction] {
        guard !message.content.isEmpty, message.status != .generating else { return [] }
        guard message.role == .assistant else { return [.copy] }
        return [.copy, .copyMarkdown] + MessageCopy.codeBlocks(in: message.content).indices.map { .copyCode($0) }
    }
}

/// Page Up and Page Down in the messages: a long message pages through itself first;
/// otherwise the next screenful's first message gets the focus.
enum MessagePaging {
    enum Step: Equatable {
        /// Scroll to this content offset, keeping the focus.
        case scroll(toY: CGFloat)
        /// Focus this message and bring it into view.
        case focus(Int, atTop: Bool)
    }

    /// - Parameters:
    ///   - frames: each message's frame in the content, in order.
    ///   - visible: the part of the content you can see (above the composer).
    static func step(down: Bool, focused: Int, frames: [CGRect], visible: CGRect) -> Step? {
        guard frames.indices.contains(focused) else { return nil }
        let page = max(40, visible.height - 48)
        let current = frames[focused]
        if down {
            if current.maxY > visible.maxY + 1 { return .scroll(toY: visible.minY + page) }
            // The next message that isn't fully in view.
            if let next = frames.indices.first(where: { $0 > focused && frames[$0].maxY > visible.maxY + 1 }) {
                return .focus(next, atTop: true)
            }
            return focused < frames.count - 1 ? .focus(frames.count - 1, atTop: false) : nil
        } else {
            if current.minY < visible.minY - 1 { return .scroll(toY: max(0, visible.minY - page)) }
            if let previous = frames.indices.last(where: { $0 < focused && frames[$0].minY < visible.minY - 1 }) {
                return .focus(previous, atTop: false)
            }
            return focused > 0 ? .focus(0, atTop: true) : nil
        }
    }
}
