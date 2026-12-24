import AppKit

enum NewYear {
    /// The garland countdown can be previewed, 5 seconds after launch and every two minutes after:
    /// defaults write local.snowhush.dock previewMidnight -bool true
    static func celebration(at date: Date = Date()) -> Double? {
        let t: Double
        if previewsMidnight {
            t = date.timeIntervalSince(launched).truncatingRemainder(dividingBy: 120) - 15
        } else {
            let parts = Calendar.current.dateComponents([.year, .month], from: date)
            guard parts.month == 12 || parts.month == 1,
                  let midnight = Calendar.current.date(from: DateComponents(year: (parts.year ?? 0) + (parts.month == 12 ? 1 : 0), month: 1, day: 1))
            else { return nil }
            t = date.timeIntervalSince(midnight)
        }
        return t >= -10 && t < 75 ? t : nil
    }

    private static let previewsMidnight = UserDefaults.standard.bool(forKey: "previewMidnight")
    private static let launched = Date()

    /// A fir with a star in place of the snowflake in the menu bar.
    static let icon: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setFill()
            let tiers: [(bottom: CGFloat, half: CGFloat, top: CGFloat)] = [(3, 7, 9), (6.5, 5.6, 11.8), (9.6, 4.2, 14.2)]
            for tier in tiers {
                let path = NSBezierPath()
                path.move(to: NSPoint(x: 9 - tier.half, y: tier.bottom))
                path.line(to: NSPoint(x: 9 + tier.half, y: tier.bottom))
                path.line(to: NSPoint(x: 9, y: tier.top))
                path.close()
                path.fill()
            }
            NSBezierPath(rect: NSRect(x: 8, y: 1, width: 2, height: 2.5)).fill()
            let star = NSBezierPath()
            for k in 0..<10 {
                let angle = CGFloat(k) * .pi / 5 + .pi / 2
                let radius: CGFloat = k % 2 == 0 ? 2.4 : 1
                let point = NSPoint(x: 9 + cos(angle) * radius, y: 15.4 + sin(angle) * radius)
                if k == 0 { star.move(to: point) } else { star.line(to: point) }
            }
            star.close()
            star.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "Snowhush"
        return image
    }()
}
