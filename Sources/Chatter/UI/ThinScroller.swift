import AppKit
import SwiftUI

/// A thin, flat scroller: a nearly square thumb over the content on a transparent track,
/// darker on hover.
/// It's always an overlay scroller, so it fades when idle and never takes space from the content.
@MainActor
final class ThinScroller: NSScroller {
    static let width: CGFloat = 10
    private static let thumbWidth: CGFloat = 7
    private static let thumbRadius: CGFloat = 1.5
    private var isHovered = false { didSet { if isHovered != oldValue { needsDisplay = true } } }

    override init(frame: NSRect) {
        super.init(frame: frame)
        // macOS resets scroll views to the system's style when that setting changes.
        NotificationCenter.default.addObserver(
            self, selector: #selector(systemStyleDidChange),
            name: NSScroller.preferredScrollerStyleDidChangeNotification, object: nil
        )
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override class func scrollerWidth(for controlSize: NSControl.ControlSize, scrollerStyle: NSScroller.Style) -> CGFloat {
        width
    }

    override class var isCompatibleWithOverlayScrollers: Bool { true }

    @objc private func systemStyleDidChange() {
        // After the scroll view has applied the system's style.
        DispatchQueue.main.async { [weak self] in self?.enclosingScrollView?.scrollerStyle = .overlay }
    }

    override func draw(_ dirtyRect: NSRect) {
        drawKnob()
    }

    /// No track, in either scroller style.
    override func drawKnobSlot(in slotRect: NSRect, highlight flag: Bool) {}

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        // With a mouse connected, macOS prefers always-visible scrollers that take space.
        enclosingScrollView?.scrollerStyle = .overlay
    }

    override func drawKnob() {
        let knob = rect(for: .knob)
        guard usableParts == .allScrollerParts, !knob.isEmpty else { return }
        let vertical = bounds.height > bounds.width
        let thumb = vertical
            ? NSRect(x: bounds.midX - Self.thumbWidth / 2, y: knob.minY + 2, width: Self.thumbWidth, height: max(0, knob.height - 4))
            : NSRect(x: knob.minX + 2, y: bounds.midY - Self.thumbWidth / 2, width: max(0, knob.width - 4), height: Self.thumbWidth)
        NSColor.labelColor.withAlphaComponent(isHovered ? 0.35 : 0.2).setFill()
        NSBezierPath(roundedRect: thumb, xRadius: Self.thumbRadius, yRadius: Self.thumbRadius).fill()
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeInActiveApp, .inVisibleRect], owner: self))
    }

    override func mouseEntered(with event: NSEvent) { isHovered = true }
    override func mouseExited(with event: NSEvent) { isHovered = false }
}

extension NSScrollView {
    /// Uses `ThinScroller` in both directions.
    func useThinScrollers() {
        guard !(verticalScroller is ThinScroller) else { return }
        verticalScroller = ThinScroller()
        horizontalScroller = ThinScroller()
        scrollerStyle = .overlay
    }
}

/// Gives every scroll view in the window thin scrollers. SwiftUI creates scroll views as
/// content appears, so it checks again whenever `trigger` changes.
struct ThinScrollers: NSViewRepresentable {
    let trigger: AnyHashable

    func makeNSView(context: Context) -> NSView { NSView() }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async { [weak view] in
            guard let root = view?.window?.contentView else { return }
            root.forEachDescendant { ($0 as? NSScrollView)?.useThinScrollers() }
        }
    }
}

extension NSView {
    func forEachDescendant(_ body: (NSView) -> Void) {
        body(self)
        subviews.forEach { $0.forEachDescendant(body) }
    }
}
