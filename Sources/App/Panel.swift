// Window of the panel that opens from the menu bar icon

import SwiftUI

enum Badge {
    case issue, update

    // the icon is centered and 18 points in size, center is relative to the center of the icon
    fileprivate static let center = NSPoint(x: 5.8, y: 5.4)
    fileprivate var radius: CGFloat { return self == .issue ? 3.25 : 4.5 }

    // problems are more important than updates
    init?(hasIssue: Bool, hasUpdate: Bool) {
        guard hasIssue || hasUpdate else { return nil }
        self = hasIssue ? .issue : .update
    }
}

// Colored badge on the menu bar icon, as macOS gives the icon itself a single color
class BadgeView: NSView {
    var badge: Badge? {
        didSet {
            isHidden = badge == nil
            if badge != oldValue { needsDisplay = true }
        }
    }

    override func draw(_: NSRect) {
        guard let badge = badge else { return }
        let center = NSPoint(x: bounds.midX + Badge.center.x, y: bounds.midY + Badge.center.y)
        (badge == .issue ? NSColor.systemRed : .systemBlue).setFill()
        // for problems this covers the dot in menubar-attentionTemplate
        NSBezierPath(ovalIn: NSRect(origin: center, size: .zero).insetBy(dx: -badge.radius, dy: -badge.radius)).fill()
        guard badge == .update else { return }
        // arrow, so it doesn't only differ in color
        let arrow = NSBezierPath()
        arrow.move(to: NSPoint(x: center.x, y: center.y - 2.4))
        arrow.line(to: NSPoint(x: center.x, y: center.y + 2.2))
        arrow.move(to: NSPoint(x: center.x - 2, y: center.y + 0.3))
        arrow.line(to: NSPoint(x: center.x, y: center.y + 2.3))
        arrow.line(to: NSPoint(x: center.x + 2, y: center.y + 0.3))
        arrow.lineWidth = 1.2
        arrow.lineCapStyle = .round
        arrow.lineJoinStyle = .round
        NSColor.white.setStroke()
        arrow.stroke()
    }

    // leave clicks to the button
    override func hitTest(_: NSPoint) -> NSView? { return nil }
}

// Icon with room for the update badge, the icon for problems already has that
func menuBarIcon(_ name: String, badge: Badge?) -> NSImage? {
    guard let icon = NSImage(named: name) else { return nil }
    icon.size = NSSize(width: 18, height: 18)
    guard badge == .update else { return icon }
    let image = NSImage(size: icon.size, flipped: false) { rect in
        icon.draw(in: rect)
        NSGraphicsContext.current?.compositingOperation = .clear
        let radius = Badge.update.radius + 1
        NSBezierPath(ovalIn: NSRect(x: rect.midX + Badge.center.x, y: rect.midY + Badge.center.y, width: 0, height: 0)
            .insetBy(dx: -radius, dy: -radius)).fill()
        return true
    }
    image.isTemplate = true
    return image
}

class Panel: NSPanel, NSWindowDelegate {
    private let anchor: NSRect
    private let screenFrame: NSRect
    private var clickMonitor: Any?
    private let onClose: () -> Void

    // anchor is the position of the menu bar icon
    init(model: PanelModel, anchor: NSRect, screen: NSScreen, onClose: @escaping () -> Void) {
        self.anchor = anchor
        screenFrame = screen.visibleFrame
        self.onClose = onClose
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .statusBar
        collectionBehavior = [.transient, .fullScreenAuxiliary, .moveToActiveSpace]
        title = "Peerlight"
        delegate = self

        let blur = NSVisualEffectView()
        blur.material = .menu
        blur.state = .active
        blur.maskImage = Panel.mask
        contentView = blur

        model.maxHeight = min(anchor.minY, screenFrame.maxY) - screenFrame.minY - 16
        model.onResize = { [weak self] size in
            // not while SwiftUI is still updating
            DispatchQueue.main.async { self?.resize(to: size) }
        }
        let hosting = NSHostingView(rootView: PanelView(model: model))
        hosting.autoresizingMask = [.width, .height]
        blur.addSubview(hosting)
        resize(to: hosting.fittingSize)
        hosting.frame = blur.bounds

        // clicks in other apps
        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) {
            [weak self] _ in self?.close()
        }
    }

    // stretchable image with round corners
    private static let mask: NSImage = {
        let radius: CGFloat = 14
        let image = NSImage(size: NSSize(width: radius * 2 + 1, height: radius * 2 + 1), flipped: false) {
            NSBezierPath(roundedRect: $0, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }()

    private func resize(to size: CGSize) {
        guard size.width > 0, size.height > 0 else { return }
        // stay below the icon and on the screen
        let x = min(max(anchor.midX - size.width / 2, screenFrame.minX + 8), screenFrame.maxX - size.width - 8)
        let top = min(anchor.minY, screenFrame.maxY) - 6
        setFrame(NSRect(x: x.rounded(), y: (top - size.height).rounded(), width: size.width, height: size.height),
                 display: true)
        invalidateShadow()
    }

    override var canBecomeKey: Bool { return true }

    // escape
    override func cancelOperation(_: Any?) { close() }

    // also when a dialog opens
    func windowDidResignKey(_: Notification) { close() }

    override func close() {
        guard let monitor = clickMonitor else { return }
        clickMonitor = nil
        NSEvent.removeMonitor(monitor)
        super.close()
        // stop following the model, this would resize the next panel
        contentView = nil
        onClose()
    }
}
