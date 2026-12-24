import AppKit

/// The blade is centred on the system pointer. The overlay never receives mouse events.
final class ShovelView: NSView {
    init() {
        super.init(frame: NSRect(x: 0, y: 0, width: 68, height: 68))
        isHidden = true
    }

    required init?(coder: NSCoder) { nil }

    func follow(_ point: CGPoint, inside: Bool) {
        isHidden = !inside
        if inside { setFrameOrigin(CGPoint(x: point.x - 27, y: point.y - 12)) }
    }

    override func draw(_ dirtyRect: NSRect) {
        NSGraphicsContext.current?.cgContext.setShadow(offset: CGSize(width: 0, height: -1), blur: 2)
        let shaft = NSBezierPath()
        shaft.move(to: NSPoint(x: 27, y: 14))
        shaft.line(to: NSPoint(x: 49, y: 48))
        shaft.lineWidth = 5
        NSColor(srgbRed: 0.93, green: 0.64, blue: 0.32, alpha: 1).setStroke()
        shaft.stroke()
        NSColor.systemOrange.setStroke()
        let grip = NSBezierPath(roundedRect: NSRect(x: 42, y: 47, width: 18, height: 12), xRadius: 5, yRadius: 5)
        grip.lineWidth = 4
        grip.stroke()
        let blade = NSBezierPath(roundedRect: NSRect(x: 3, y: 4, width: 48, height: 16), xRadius: 5, yRadius: 5)
        NSColor(srgbRed: 0.1, green: 0.57, blue: 0.82, alpha: 0.95).setFill()
        blade.fill()
        NSColor.white.setStroke()
        blade.stroke()
        NSColor.white.setFill()
        NSRect(x: 6, y: 5, width: 42, height: 2).fill()
    }
}
