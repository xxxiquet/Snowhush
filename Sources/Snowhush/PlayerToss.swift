import CoreGraphics
import Foundation

/// Coordinates relative to the top of the Dock. A throw can leave the shelf.
struct PlayerToss {
    enum Stage { case held, flight, digging, returning }
    let id: Int
    var position: CGPoint
    var velocity: CGPoint = .zero
    var stage: Stage = .held
    var time: CGFloat = 0
    var tilt: CGFloat = 0
    var depth: CGFloat = 0
    var impact: CGPoint = .zero
    var home: CGPoint = .zero
    var pose = PlayPose.held(0)
    var waitForHelp = false
    var stayOnWindow = false
    private(set) var pressed = false
    private var motion: CGFloat = 0
    private var lastMove: TimeInterval = 0
    private var landingTilt: CGFloat = 0
    private var offset: CGPoint

    init(id: Int, feet: CGPoint, mouse: CGPoint, now: TimeInterval) {
        self.id = id
        position = feet
        offset = CGPoint(x: feet.x - mouse.x, y: feet.y - mouse.y)
        lastMove = now
    }

    mutating func move(to point: CGPoint, at now: TimeInterval) {
        guard stage == .held else { return }
        let target = CGPoint(x: point.x + offset.x, y: point.y + offset.y)
        let dt = max(1.0 / 240, now - lastMove)
        let dx = target.x - position.x, dy = target.y - position.y
        if dx != 0 || dy != 0 {
            velocity.x = 0.3 * velocity.x + 0.7 * dx / dt
            velocity.y = 0.3 * velocity.y + 0.7 * dy / dt
            position = target
            lastMove = now
        }
    }

    mutating func release(at now: TimeInterval) {
        guard stage == .held else { return }
        if now - lastMove > 0.1 { velocity = .zero }
        velocity.x = max(-1300, min(1300, velocity.x))
        velocity.y = max(-1200, min(1050, velocity.y))
        stage = .flight
        time = 0
    }

    mutating func fall() {
        stage = .flight
        time = 0
        waitForHelp = false
        stayOnWindow = false
        pressed = false
        velocity = .zero
    }

    mutating func step(dt: CGFloat, bounds: CGRect, width: CGFloat,
                       landing: (CGFloat, CGFloat) -> (surface: CGFloat, depth: CGFloat),
                       snow: (CGFloat) -> CGFloat) -> Bool {
        // Recheck the release position even if mouse-up arrived between two frames.
        if stage == .held || (stage == .flight && time == 0) {
            // A small overlap lets the feet press through a shallow bank without
            // missing the ledge between mouse events.
            var floor = landing(position.x, position.y + 12)
            if floor.depth < 2 || floor.surface < position.y {
                floor = landing(position.x, position.y)
            }
            let immersion = floor.surface - position.y
            depth = min(floor.depth, max(0, immersion))
            impact = CGPoint(x: position.x, y: floor.surface)
            if stage == .flight && depth >= 2 && immersion <= floor.depth + 12 {
                stage = .digging
                pressed = true
                motion = 0
                landingTilt = 0
                velocity = .zero
                position.y = impact.y - depth
            }
        }
        if stage != .digging || !waitForHelp || time < 0.55 { time += dt }
        motion += dt
        let beat = Int(motion * 8) & 1
        switch stage {
        case .held:
            pose = .held(beat)
            tilt = 0.13 * sin(time * 8)
        case .flight:
            let oldY = position.y
            velocity.y -= 1750 * dt
            position.x += velocity.x * dt
            position.y += velocity.y * dt
            if position.x < bounds.minX || position.x > bounds.maxX {
                position.x = min(bounds.maxX, max(bounds.minX, position.x))
                velocity.x *= -0.5
            }
            if position.y > bounds.maxY {
                position.y = bounds.maxY
                velocity.y = min(0, velocity.y)
            }
            let direction: CGFloat = velocity.x >= 0 ? 1 : -1
            tilt = direction * min(2, time * 4.5 + abs(velocity.x) / 1100)
            pose = .held(beat)
            let floor = landing(position.x, oldY)
            if velocity.y <= 0 && position.y <= floor.surface {
                position.y = floor.surface
                impact = position
                depth = min(24, floor.depth, 6 + abs(velocity.y) / 60)
                landingTilt = direction * (abs(tilt) > 1.45 && depth > 4 ? 2 : 1)
                tilt = landingTilt
                stage = .digging
                time = 0
            }
        case .digging:
            let floor = landing(impact.x, impact.y + 2)
            impact.y = floor.surface
            if pressed {
                // Start at the chosen feet position. Shoveling lowers the surface,
                // never the player. A deeper tunnel takes more strokes to climb.
                let speed: CGFloat = waitForHelp ? 30 : 63
                let stroke = 1 + sin(motion * 15) * 0.55
                let remaining = max(0, floor.surface - position.y)
                let unassisted = waitForHelp ? max(0, remaining - 20) : remaining
                let travel = motion > 0.4 ? min(unassisted, speed * stroke * dt) : 0
                position.y = min(floor.surface, max(floor.surface - floor.depth, position.y + travel))
                depth = max(0, floor.surface - position.y)
                if depth > 0.01 { time = min(time, 1.12) }
                tilt = sin(motion * 15) * 0.14
                pose = depth > 3 ? .scramble(beat) : .getUp
            } else {
                let emerge = min(1, max(0, (time - 0.65) / 0.75))
                let sink = min(1, time / 0.13) * (1 - emerge)
                depth = min(depth, floor.depth)
                position.y = floor.surface - depth * sink
                tilt = landingTilt * (1 - emerge) + sin(motion * 23) * 0.09 * sink
                pose = time < 0.15 ? .down : emerge < 0.6 ? .held(beat) : .getUp
            }
            if time >= 1.5 {
                if stayOnWindow || (pressed && position.x >= 18 && position.x <= width - 18 && position.y >= 0) {
                    tilt = 0
                    pose = .stand
                    return true
                }
                home.x = min(width - 18, max(18, position.x))
                impact = position
                stage = .returning
                time = 0
            }
        case .returning:
            let t = min(1, time / 0.65)
            home.x = min(width - 18, max(18, home.x))
            home.y = snow(home.x)
            position.x = impact.x + (home.x - impact.x) * t
            position.y = impact.y + (home.y - impact.y) * t + 180 * t * (1 - t)
            tilt = 0
            pose = t > 0.87 ? .scoop : .cheer
            return t >= 1
        }
        return false
    }
}
