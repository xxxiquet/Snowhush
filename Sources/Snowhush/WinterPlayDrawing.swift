import AppKit

extension WinterPlay {
    var anchors: CGRect? { castle?.bounds }
}

enum WinterPlayDrawing {
    private static let snowcap = NSColor(srgbRed: 0.96, green: 0.98, blue: 1, alpha: 1)

    static func scenery(_ play: WinterPlay, in ctx: CGContext, light: SIMD3<Float> = .init(repeating: 1)) {
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        if let fort = play.castle { draw(fort, rear: true, in: ctx, light: light) }
        ctx.restoreGState()
    }

    static func foreground(_ play: WinterPlay, in ctx: CGContext, light: SIMD3<Float> = .init(repeating: 1)) {
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        if let fort = play.castle { draw(fort, rear: false, in: ctx, light: light) }
        for chip in play.fragments where play.collapseTime < chip.life {
            let t = play.collapseTime
            let x = chip.start.x + chip.velocity.x * t
            let y = chip.start.y + chip.velocity.y * t - 305 * t * t
            let opacity = min(1, (chip.life - t) * 3)
            ctx.saveGState()
            ctx.translateBy(x: x.rounded(), y: y.rounded())
            ctx.rotate(by: chip.spin * t)
            ctx.setAlpha(opacity)
            drawBrick(CGRect(x: -chip.size / 2, y: 0, width: chip.size * 1.24, height: chip.size),
                      depth: max(1, chip.size * 0.26), rear: false, in: ctx, light: light)
            ctx.restoreGState()
        }
        if let p = play.projectile {
            let spot = p.point(at: play.projectileTime)
            if play.projectileTime < p.duration {
                snowcap.setFill()
                NSBezierPath(ovalIn: CGRect(x: spot.x - 3, y: spot.y - 3, width: 6, height: 6)).fill()
            } else {
                let t = play.projectileTime - p.duration
                snowcap.withAlphaComponent(max(0, 1 - t * 4)).setFill()
                for i in 0..<10 {
                    let a = CGFloat(i) * .pi / 5
                    let r = 5 + t * CGFloat(56 + i * 5)
                    CGRect(x: spot.x + r * cos(a), y: spot.y + r * sin(a) - 145 * t * t,
                           width: 2, height: 2).fill()
                }
            }
        }
        ctx.restoreGState()
    }

    static func sled(in ctx: CGContext) {
        ctx.saveGState()
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        let red = NSColor(srgbRed: 0.79, green: 0.24, blue: 0.27, alpha: 1)
        let rail = NSBezierPath()
        rail.move(to: CGPoint(x: -17, y: -3))
        rail.line(to: CGPoint(x: 15, y: -3))
        rail.curve(to: CGPoint(x: 20, y: 5), controlPoint1: CGPoint(x: 19, y: -3), controlPoint2: CGPoint(x: 21, y: 1))
        rail.lineWidth = 2.5
        red.setStroke()
        rail.stroke()
        NSColor(srgbRed: 0.68, green: 0.39, blue: 0.23, alpha: 1).setFill()
        CGRect(x: -15, y: 2, width: 32, height: 3).fill()
        CGRect(x: -12, y: -2, width: 2, height: 5).fill()
        CGRect(x: 11, y: -2, width: 2, height: 5).fill()
        ctx.restoreGState()
    }

    static func flag(_ flag: WinterPlay.Flag, at point: CGPoint, height: CGFloat,
                     time: CGFloat, in ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: point.x.rounded(), y: point.y.rounded())
        NSColor(srgbRed: 0.50, green: 0.36, blue: 0.27, alpha: 1).setFill()
        CGRect(x: -1, y: 0, width: 2, height: height).fill()
        snowcap.setFill()
        NSBezierPath(ovalIn: CGRect(x: -1.6, y: height - 1.5, width: 3.2, height: 3.2)).fill()

        let wave = sin(time * 4 + CGFloat(flag.rawValue) * 2.8) * 1.5
        let pennant = NSBezierPath()
        pennant.move(to: CGPoint(x: 1, y: height - 1))
        pennant.curve(to: CGPoint(x: 13, y: height - 3 + wave),
                      controlPoint1: CGPoint(x: 6, y: height + wave), controlPoint2: CGPoint(x: 8, y: height - 4))
        pennant.line(to: CGPoint(x: 1, y: height - 9))
        pennant.close()
        (flag == .red ? NSColor(srgbRed: 0.86, green: 0.24, blue: 0.31, alpha: 1) :
             NSColor(srgbRed: 0.20, green: 0.63, blue: 0.43, alpha: 1)).setFill()
        pennant.fill()
        ctx.restoreGState()
    }

    private static func drawBrick(_ box: CGRect, depth: CGFloat, rear: Bool, in ctx: CGContext, light: SIMD3<Float>) {
        func lit(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> NSColor {
            NSColor(srgbRed: r * CGFloat(light.x), green: g * CGFloat(light.y), blue: b * CGFloat(light.z), alpha: 1)
        }
        let front = NSBezierPath(roundedRect: box.insetBy(dx: -0.5, dy: -0.5), xRadius: 2.9, yRadius: 2.6)
        let side = NSBezierPath()
        side.move(to: CGPoint(x: box.maxX - 0.9, y: box.minY + 1))
        side.line(to: CGPoint(x: box.maxX + depth - 0.7, y: box.minY + depth + 0.5))
        side.line(to: CGPoint(x: box.maxX + depth - 0.4, y: box.maxY + depth - 1))
        side.line(to: CGPoint(x: box.maxX - 0.7, y: box.maxY))
        side.close()
        lit(0.82, 0.86, 0.91).setFill()
        side.fill()

        let top = NSBezierPath()
        top.move(to: CGPoint(x: box.minX, y: box.maxY - 0.9))
        top.curve(to: CGPoint(x: box.minX + depth + 2, y: box.maxY + depth),
                  controlPoint1: CGPoint(x: box.minX + 1, y: box.maxY + depth * 0.5),
                  controlPoint2: CGPoint(x: box.minX + depth, y: box.maxY + depth))
        top.line(to: CGPoint(x: box.maxX + depth - 0.4, y: box.maxY + depth - 1))
        top.line(to: CGPoint(x: box.maxX - 0.7, y: box.maxY - 0.55))
        top.close()
        lit(0.96, 0.97, 0.99).setFill()
        top.fill()

        (rear ? lit(0.86, 0.89, 0.94) : lit(0.92, 0.94, 0.97)).setFill()
        front.fill()
    }

    /// The snow already drawn below this view covers the buried part of the fortress.
    /// The small overlap accounts for the soft edge of the snow shader.
    static func clipToSnowbank(_ fort: WinterPlay.Castle, in ctx: CGContext) {
        guard let first = fort.snowline.first, let last = fort.snowline.last else { return }
        let edgeOverlap: CGFloat = 2
        let peak = fort.snowline.map(\.y).max() ?? fort.base
        let ceiling = max(fort.bounds.maxY, peak) + 40
        ctx.beginPath()
        ctx.move(to: CGPoint(x: first.x, y: ceiling))
        for point in fort.snowline {
            ctx.addLine(to: CGPoint(x: point.x, y: point.y - edgeOverlap))
        }
        ctx.addLine(to: CGPoint(x: last.x, y: ceiling))
        ctx.closePath()
        ctx.clip()
    }

    private static func draw(_ fort: WinterPlay.Castle, rear: Bool, in ctx: CGContext, light: SIMD3<Float>) {
        ctx.saveGState()
        clipToSnowbank(fort, in: ctx)
        ctx.translateBy(x: fort.x, y: fort.base)
        ctx.scaleBy(x: 1, y: fort.settling)
        for brick in WinterPlay.Castle.bricks.prefix(fort.placed) where brick.rear == rear {
            drawBrick(brick.box, depth: brick.depth, rear: rear, in: ctx, light: light)
        }
        if !rear {
            for banner in WinterPlay.Flag.allCases where fort.planted.contains(banner) {
                flag(banner, at: CGPoint(x: banner.x, y: WinterPlay.Flag.foot), height: 20,
                     time: fort.age, in: ctx)
            }
        }
        ctx.restoreGState()
    }
}
