import AppKit

// Only these small areas take mouse events. The scene and Dock stay click-through.
final class PlayerHandle: NSPanel {
    weak var owner: DockGameView?
    let index: Int

    init(index: Int, owner: DockGameView) {
        self.index = index
        self.owner = owner
        super.init(contentRect: NSRect(x: 0, y: 0, width: 23, height: 34),
                   styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        isOpaque = false
        backgroundColor = .black.withAlphaComponent(0.01)
        ignoresMouseEvents = false
        hasShadow = false
        animationBehavior = .none
        level = OverlayWindow.belowDockLevel
        collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
    }

    override var canBecomeKey: Bool { false }
    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown, .leftMouseDragged, .leftMouseUp:
            owner?.handle(event.type, id: index, at: convertPoint(toScreen: event.locationInWindow), now: event.timestamp)
        default: super.sendEvent(event)
        }
    }
}

final class DockGameView: NSView {
    var edges: [PlayEdge] = []
    var snowLight = SIMD3<Float>(repeating: 1)
    private weak var simulation: SnowSimulation?
    private let sprites = DockSprites()
    let buriedPlayer = NSImageView(frame: .zero)
    private(set) var game: DockGame?
    private var last: CFTimeInterval = 0
    private var origin = CGPoint.zero
    private var handles: [PlayerHandle] = []
    private var allowMouse = false
    var acceptsGrabs = true {
        didSet {
            if !acceptsGrabs {
                allowMouse = false
                game?.drop(now: .infinity)
                for panel in handles where panel.isVisible { panel.orderOut(nil) }
            }
        }
    }
    var neededHeight: CGFloat = 0

    func hide() {
        simulation?.holdingPlayer = false
        buriedPlayer.isHidden = true
        isHidden = true
        allowMouse = false
        game?.resetCursor()
        game?.drop(now: .infinity)
        for panel in handles where panel.isVisible { panel.orderOut(nil) }
    }

    func close() {
        hide()
        handles.forEach { $0.close() }
        handles.removeAll()
    }

    fileprivate func handle(_ type: NSEvent.EventType, id: Int, at mouse: CGPoint, now: TimeInterval) {
        guard allowMouse, let window else { return }
        let world = window.convertPoint(fromScreen: mouse)
        let point = CGPoint(x: world.x - origin.x, y: world.y - origin.y)
        if type == .leftMouseDown {
            game?.grab(id, at: point, now: now)
        } else if game?.toss?.id == id {
            game?.drag(to: point, now: now)
            if type == .leftMouseUp { game?.drop(now: now) }
        }
        simulation?.holdingPlayer = game?.toss?.stage == .held
    }

    private func placeHandles() {
        guard let game, let window else { return }
        if handles.isEmpty { handles = game.players.indices.map { PlayerHandle(index: $0, owner: self) } }
        for panel in handles {
            let p = game.players[panel.index]
            let held = game.toss?.stage == .held && game.toss?.id == panel.index
            guard allowMouse && game.phase != .arrive && (game.toss == nil || held) else {
                if panel.isVisible { panel.orderOut(nil) }
                continue
            }
            if held { continue } // Keep the original mouse-down window until mouse-up.
            let feet = window.convertPoint(toScreen: CGPoint(x: p.x + origin.x, y: p.y + origin.y))
            let pos = CGPoint(x: (feet.x - 11).rounded(), y: feet.y.rounded())
            if panel.frame.origin != pos { panel.setFrameOrigin(pos) }
            if !panel.isVisible {
                panel.orderFrontRegardless()
                FixedSpace.hold(panel)
            }
        }
    }

    func advance(shelf: CGRect?, simulation: SnowSimulation, visible: Bool = true, now: CFTimeInterval = CACurrentMediaTime()) {
        self.simulation = simulation
        guard let shelf, shelf.height > 4, simulation.modes.contains(.snow) else { hide(); return }
        let padding = ceil(shelf.height * 0.42)
        let right = shelf.maxX - padding
        let besideTree = CGFloat(simulation.treeStand.x) + 47
        let room = simulation.tree != nil && right - besideTree >= 80
        let left = room ? max(shelf.minX + padding, besideTree) : shelf.minX + padding
        let width = floor(right - left)
        guard width >= 80 else { hide(); return }
        if game == nil { game = DockGame(width: width); last = now }
        if !visible && !isHidden { hide() }
        guard now - last >= 1.0 / 61 else { return }
        let elapsed = min(now - last, 0.5)
        last = now
        let start = CGPoint(x: left, y: ceil(shelf.maxY))
        if origin != start { game?.shiftOrigin(from: origin, to: start); origin = start }
        game?.resize(to: width)
        game?.visitsTree = false
        allowMouse = visible && acceptsGrabs && !simulation.shoveling
        if !allowMouse { game?.drop(now: .infinity); simulation.holdingPlayer = false }
        let cursor: CGPoint? = window.flatMap { host in
            guard allowMouse, let screen = host.screen, screen.frame.contains(NSEvent.mouseLocation) else { return nil }
            let point = host.convertPoint(fromScreen: NSEvent.mouseLocation)
            return CGPoint(x: point.x - start.x, y: point.y - start.y)
        }
        let flightBounds = CGRect(x: 16 - left, y: -start.y, width: CGFloat(simulation.width) - 32,
                                  height: CGFloat(simulation.height) - 35)
        let platforms = edges.map { simulation.localEdge($0, origin: start) }.filter { $0.y > 0 }
        let steps = max(1, Int(ceil(elapsed * 60)))
        for _ in 0..<steps {
            let terrain = WinterPlay.Terrain(treeX: room ? CGFloat(simulation.treeStand.x) - left : nil) { range, limit, fraction in
                simulation.clearPlaySnow(in: (left + range.lowerBound)...(left + range.upperBound),
                                         above: start.y + limit, fraction: fraction)
            }
            game?.advance(dt: elapsed / CGFloat(steps), cursor: cursor, bounds: flightBounds, edges: platforms,
                          terrain: terrain, dig: { point, id in
                simulation.dig(at: CGPoint(x: point.x + left, y: point.y + start.y), window: id)
            }, landing: { x, y in
                let worldX = x + left
                let hit = simulation.landing(at: worldX, below: y + start.y, includeWindows: false)
                if worldX >= shelf.minX && worldX <= shelf.maxX && hit.surface < start.y { return (0, 0) }
                return (hit.surface - start.y, hit.depth)
            }) { x in
                simulation.walkingHeight(at: left + x, shelf: start.y) - start.y
            }
            if game?.nudgedTree == true { simulation.tree?.nudgeFromPlayer() }
        }
        guard visible, let game else { return }
        isHidden = false
        // A deep bank shouldn't force us to repaint empty space below the runners.
        let low = min(game.winter.anchors?.minY ?? .infinity, game.players.map { min($0.y, $0.climb?.ladder?.bottom ?? $0.y) }.min() ?? 0,
                      game.ball?.y ?? .infinity)
        let high = max(game.winter.anchors.map { $0.maxY + 40 } ?? 0, game.players.map(\.y).max() ?? 0, game.ball?.y ?? 0)
        let offShelf = game.falling || game.players.contains { $0.climb != nil }
        let minimum = offShelf ? -start.y : 0
        let bottom = start.y + max(minimum, floor((low - 24) / 64) * 64)
        let top = min(CGFloat(simulation.height), start.y + max(185, ceil((high + 50) / 64) * 64))
        let outside = game.edge != nil || offShelf
        let playerLeft = (game.players.map(\.x).min() ?? 18) - 18
        let minX = outside ? 0 : max(0, start.x + min(0, playerLeft, game.winter.anchors?.minX ?? 0))
        let maxX = outside ? CGFloat(simulation.width) : start.x + width
        let area = game.toss == nil ? CGRect(x: minX, y: bottom, width: maxX - minX, height: top - bottom) :
            CGRect(x: 0, y: 0, width: CGFloat(simulation.width), height: CGFloat(simulation.height))
        if frame != area { frame = area }
        neededHeight = area.maxY
        placeHandles()
        // A faint silhouette keeps the chosen depth readable through opaque drifts.
        if let t = game.toss, (t.stage == .held || t.pressed), t.depth > 8, acceptsGrabs {
            let pose = game.players[t.id].pose
            let feet = t.impact.y - t.depth
            buriedPlayer.image = sprites.image(t.id, pose)
            buriedPlayer.frame = CGRect(x: (start.x + t.position.x - 36).rounded(),
                                        y: (start.y + feet - 16).rounded(), width: 72, height: 68)
            buriedPlayer.alphaValue = min(1, (t.depth - 8) / 24) * (t.stage == .held ? 0.54 : 0.32)
            buriedPlayer.isHidden = false
        } else {
            buriedPlayer.isHidden = true
        }
        needsDisplay = true
    }

    private func drawShovel(_ stroke: CGFloat, in ctx: CGContext) {
        let lift = max(0, sin((stroke - 0.28) * .pi / 0.72))
        ctx.saveGState()
        ctx.translateBy(x: 8, y: 12 + 4 * lift)
        ctx.rotate(by: -0.62 + 1.28 * lift)
        NSColor.brown.setFill()
        CGRect(x: -3, y: -1, width: 18, height: 3).fill()
        NSColor.systemOrange.setFill()
        CGRect(x: -5, y: -3, width: 4, height: 7).fill()
        NSColor(calibratedRed: 0.16, green: 0.49, blue: 0.85, alpha: 1).setFill()
        CGRect(x: 12, y: -4, width: 8, height: 9).fill()
        NSColor.white.setFill()
        CGRect(x: 19, y: -4, width: 2, height: 9).fill()
        ctx.restoreGState()
        if stroke > 0.53 {
            NSColor.white.setFill()
            let t = (stroke - 0.53) * 2.13
            for i in 0..<7 {
                let x = 20 - t * CGFloat(32 + 3 * i)
                let y = 24 + t * (CGFloat(54 + 8 * (i % 4)) - 88 * t)
                if y > 0 { CGRect(x: x, y: y, width: 2, height: 2).fill() }
            }
        }
    }

    private func drawLadder(_ ladder: DockGame.Runner.Ladder, in ctx: CGContext) {
        let height = (ladder.top - ladder.bottom).rounded()
        guard height > 0 else { return }
        ctx.saveGState()
        ctx.translateBy(x: ladder.x.rounded(), y: ladder.bottom.rounded())
        ctx.setAlpha(ladder.opacity)
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        let bark = NSColor(srgbRed: 0.34, green: 0.18, blue: 0.10, alpha: 1)
        let wood = NSColor(srgbRed: 0.88, green: 0.54, blue: 0.24, alpha: 1)
        let light = NSColor(srgbRed: 1, green: 0.83, blue: 0.52, alpha: 1)
        for x: CGFloat in [-9, 6] {
            bark.setFill()
            CGRect(x: x, y: 0, width: 4, height: height).fill()
            wood.setFill()
            CGRect(x: x + 1, y: 0, width: 2, height: height).fill()
        }
        for y in stride(from: CGFloat(4), to: height, by: 10) {
            bark.setFill()
            CGRect(x: -9, y: y, width: 19, height: 4).fill()
            light.setFill()
            CGRect(x: -8, y: y + 2, width: 17, height: 2).fill()
        }
        ctx.restoreGState()
    }

    private func drawPlayers(_ game: DockGame, in ctx: CGContext) {
        for (id, p) in game.players.enumerated().sorted(by: { $0.element.y > $1.element.y }) {
            ctx.saveGState()
            if let splash = p.splash {
                ctx.clip(to: CGRect(x: p.x - 50, y: splash.level, width: 100, height: 100))
            }
            if let t = game.toss, t.id == id, (t.stage == .digging || t.stage == .held), t.depth > 0 {
                ctx.clip(to: CGRect(x: p.x - 50, y: t.impact.y, width: 100, height: 100))
            }
            let offset = 8 * abs(sin(p.tilt * .pi / 2))
            let feet = game.toss.flatMap { t in
                t.id == id && t.stage == .held && t.depth > 0 ? t.impact.y - t.depth : nil
            } ?? p.y
            ctx.translateBy(x: p.x.rounded(), y: (feet - offset).rounded())
            if p.tilt != 0 {
                ctx.translateBy(x: 0, y: 17)
                ctx.rotate(by: -p.tilt * .pi / 2)
                ctx.translateBy(x: 0, y: -17)
            }
            ctx.scaleBy(x: p.face, y: 1)
            if p.sled { WinterPlayDrawing.sled(in: ctx) }
            sprites.image(id, p.pose)
                .draw(at: CGPoint(x: -36, y: -16), from: .zero, operation: .sourceOver, fraction: 1)
            if let stroke = p.shovel { drawShovel(stroke, in: ctx) }
            if let flag = p.carryingFlag {
                WinterPlayDrawing.flag(flag, at: CGPoint(x: 10, y: 11), height: 17, time: game.time, in: ctx)
            }
            ctx.restoreGState()
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let game, let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.clip(to: bounds)
        ctx.translateBy(x: origin.x - frame.minX, y: origin.y - frame.minY)
        ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 2, color: NSColor.black.withAlphaComponent(0.5).cgColor)
        WinterPlayDrawing.scenery(game.winter, in: ctx, light: snowLight)
        for p in game.players {
            if let ladder = p.climb?.ladder { drawLadder(ladder, in: ctx) }
            if let splash = p.splash {
                NSColor.white.setFill()
                let t = splash.elapsed
                for i in 0..<18 {
                    let rise = t * (CGFloat(75 + i * 31 % 94) - 300 * t)
                    if rise > 0 {
                        CGRect(x: p.x + CGFloat(i - 9) * 11 * t, y: splash.level + rise, width: 3, height: 3).fill()
                    }
                }
            }
        }
        drawPlayers(game, in: ctx)
        WinterPlayDrawing.foreground(game.winter, in: ctx, light: snowLight)
        NSColor.white.setFill()
        if let t = game.toss, t.stage == .digging && t.depth > 0 {
            let elapsed = t.time < 0.65 ? t.time : t.time - 0.65
            for i in 0..<18 {
                let v = CGFloat(i - 9) * 11
                let y = elapsed * (CGFloat(75 + i * 31 % 94) - 300 * elapsed)
                guard y > 0 else { continue }
                NSRect(x: t.impact.x + v * elapsed, y: t.impact.y + y, width: 3, height: 3).fill()
            }
        }
        if let ball = game.ball {
            NSBezierPath(ovalIn: NSRect(x: ball.x - 3, y: ball.y - 3, width: 6, height: 6)).fill()
        } else if game.phase == .reaction, let point = game.shot?.end, game.time < 0.35 {
            for i in 0..<10 {
                let angle = CGFloat(i) * .pi / 5
                let r = 3 + game.time * CGFloat(40 + (i % 3) * 20)
                NSRect(x: point.x + cos(angle) * r, y: point.y + sin(angle) * r - 115 * game.time * game.time,
                       width: 2, height: 2).fill()
            }
        }
    }
}
