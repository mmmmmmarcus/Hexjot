import AppKit

/// Hosts the note content and adds resize handles on every edge and corner above it.
///
/// The window is transparent and draws its own rounded glass, so it cannot rely on the
/// window server's resize zones. Those zones sit mostly outside the visible shape, and dragging
/// the background moves the window. These handles hit-test only in a thin band along the
/// window's edges and change the frame themselves. Every other click reaches the content below.
final class ResizableContentView: NSView {
    init(content: NSView) {
        super.init(frame: content.frame)
        content.frame = bounds
        content.autoresizingMask = [.width, .height]
        addSubview(content)
        let handles = WindowResizeHandles(frame: bounds)
        handles.autoresizingMask = [.width, .height]
        addSubview(handles)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}

private final class WindowResizeHandles: NSView {
    /// How far into the window the edge bands reach. Kept narrow so the scroller and text stay usable.
    private static let edge: CGFloat = 5
    /// Corner squares are larger because the rounded corner itself is transparent.
    private static let corner: CGFloat = 16

    private struct Zone {
        let rect: NSRect
        let position: NSCursor.FrameResizePosition
        let left, right, bottom, top: Bool
    }

    override var isFlipped: Bool { false }
    override var mouseDownCanMoveWindow: Bool { false }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    private var zones: [Zone] {
        let b = bounds, e = Self.edge, c = Self.corner
        return [
            Zone(rect: NSRect(x: b.minX, y: b.minY, width: c, height: c),
                 position: .bottomLeft, left: true, right: false, bottom: true, top: false),
            Zone(rect: NSRect(x: b.maxX - c, y: b.minY, width: c, height: c),
                 position: .bottomRight, left: false, right: true, bottom: true, top: false),
            Zone(rect: NSRect(x: b.minX, y: b.maxY - c, width: c, height: c),
                 position: .topLeft, left: true, right: false, bottom: false, top: true),
            Zone(rect: NSRect(x: b.maxX - c, y: b.maxY - c, width: c, height: c),
                 position: .topRight, left: false, right: true, bottom: false, top: true),
            Zone(rect: NSRect(x: b.minX, y: b.minY, width: e, height: b.height),
                 position: .left, left: true, right: false, bottom: false, top: false),
            Zone(rect: NSRect(x: b.maxX - e, y: b.minY, width: e, height: b.height),
                 position: .right, left: false, right: true, bottom: false, top: false),
            Zone(rect: NSRect(x: b.minX, y: b.minY, width: b.width, height: e),
                 position: .bottom, left: false, right: false, bottom: true, top: false),
            Zone(rect: NSRect(x: b.minX, y: b.maxY - e, width: b.width, height: e),
                 position: .top, left: false, right: false, bottom: false, top: true),
        ]
    }

    private func zone(at point: NSPoint) -> Zone? {
        zones.first { $0.rect.contains(point) }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let superview else { return nil }
        return zone(at: convert(point, from: superview)) == nil ? nil : self
    }

    override func resetCursorRects() {
        // Corners come first in `zones`, and AppKit gives later rects priority, so add them last.
        for zone in zones.reversed() {
            addCursorRect(zone.rect, cursor: .frameResize(position: zone.position, directions: .all))
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard let window, let zone = zone(at: convert(event.locationInWindow, from: nil)) else { return }
        let start = NSEvent.mouseLocation
        let initial = window.frame
        let minimum = window.minSize
        let limits = window.screen?.visibleFrame ?? .infinite

        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]),
              next.type == .leftMouseDragged {
            let now = NSEvent.mouseLocation
            let dx = now.x - start.x, dy = now.y - start.y
            var frame = initial
            if zone.right {
                frame.size.width = max(minimum.width, min(initial.width + dx, limits.maxX - initial.minX))
            }
            if zone.left {
                let width = max(minimum.width, min(initial.width - dx, initial.maxX - limits.minX))
                frame.origin.x = initial.maxX - width
                frame.size.width = width
            }
            if zone.top {
                frame.size.height = max(minimum.height, min(initial.height + dy, limits.maxY - initial.minY))
            }
            if zone.bottom {
                let height = max(minimum.height, min(initial.height - dy, initial.maxY - limits.minY))
                frame.origin.y = initial.maxY - height
                frame.size.height = height
            }
            if abs(frame.height - initial.height) > 1 && UserDefaults.standard.object(forKey: "note.auto-height") as? Bool != false {
                UserDefaults.standard.set(false, forKey: "note.auto-height")
            }
            window.setFrame(frame, display: true)
        }
        window.invalidateCursorRects(for: self)
    }
}

extension NSWindow {
    /// Resets a restored frame that no longer fits on a connected display, such as one saved while
    /// the window was taller than the screen or placed on a display that is now disconnected.
    func resetFrameIfOffscreen(defaultSize: NSSize) {
        let fits = NSScreen.screens.contains { screen in
            let visible = screen.visibleFrame
            return visible.contains(NSPoint(x: frame.midX, y: frame.maxY - 1))
                && frame.width <= visible.width + 1 && frame.height <= visible.height + 1
        }
        guard !fits else { return }
        let visible = (screen ?? NSScreen.main)?.visibleFrame ?? .zero
        let size = NSSize(width: min(defaultSize.width, visible.width),
                          height: min(defaultSize.height, visible.height))
        setFrame(NSRect(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2,
                        width: size.width, height: size.height), display: false)
    }
}
