import CoreGraphics

/// A continuous, exposed stretch of a window. The tracker uses screen coordinates,
/// the game converts to Dock coordinates once per frame. A bare sill is playable too.
struct PlayEdge {
    let id: CGWindowID
    let left, right, y: CGFloat
    var snow: SnowLayer?
    var origin = CGPoint.zero
    var span: CGFloat { right - left }
    func contains(_ x: CGFloat) -> Bool { x >= left && x <= right }
    func inside(_ x: CGFloat) -> CGFloat { min(right - 18, max(left + 18, x)) }
    func height(_ x: CGFloat) -> CGFloat {
        guard let snow, let i = snow.index(at: Float(x + origin.x)), snow.visible[i] else { return y }
        return max(y, CGFloat(snow.surface(i)) - origin.y)
    }

    static func contact(x: CGFloat, below y: CGFloat, edges: [Self],
                        base: (surface: CGFloat, depth: CGFloat)) -> (surface: CGFloat, depth: CGFloat, edge: Self?) {
        var hit = (surface: base.surface, depth: base.depth, edge: Optional<Self>.none)
        for candidate in edges where candidate.contains(x) && candidate.y <= y + 1 {
            let top = candidate.height(x)
            if top >= hit.surface { hit = (top, top - candidate.y, candidate) }
        }
        return hit
    }

    static func exposed(_ window: WindowSurface, width: CGFloat) -> [Self] {
        let y = window.frame.maxY
        let inset = max(0, window.cornerRadius - 12)
        let left = max(0, window.frame.minX + inset)
        let right = min(width, window.frame.maxX - inset)
        guard right - left >= 80 else { return [] }
        var start = left
        var result: [Self] = []
        func append(until end: CGFloat) {
            if end - start >= 80 {
                result.append(Self(id: window.id, left: start, right: end, y: y))
            }
        }
        for rect in window.blockers.sorted(by: { $0.minX < $1.minX })
        where rect.maxY > y && rect.minY < y + 34 && rect.maxX > start && rect.minX < right {
            append(until: rect.minX)
            start = max(start, rect.maxX)
        }
        append(until: right)
        return result
    }
}

extension DockGame.Runner {
    struct Ladder {
        let x, bottom, top, opacity: CGFloat
    }

    struct Splash {
        let level, elapsed: CGFloat
    }

    struct Climb {
        var from: CGPoint
        let delay: CGFloat
        let lane: CGFloat
        var elapsed: CGFloat = 0
        var ladder: Ladder?
        var jumpDuration: CGFloat?
        var landingTime: CGFloat = 0

        init(_ runner: DockGame.Runner, edge: PlayEdge, index: Int) {
            from = CGPoint(x: runner.x, y: runner.y)
            delay = 0.16 * CGFloat(index)
            // Separate footholds, anchored to the target window as it moves.
            let step = min(32, (edge.span - 36) / 4)
            let start = min(edge.right - 18 - 4 * step, max(edge.left + 18, runner.x - 2 * step))
            lane = edge.inside(start + CGFloat(index) * step) - edge.left
        }
    }

    mutating func land(at top: CGFloat, depth: CGFloat, deep: CGFloat, elapsed: CGFloat) -> Bool {
        guard depth > deep else {
            y = top
            pose = elapsed < 0.16 ? .scoop : .getUp
            return elapsed >= 0.4
        }
        let sink = min(1, elapsed / 0.15) * min(1, max(0, (1.04 - elapsed) / 0.68))
        y = top - min(25, depth) * sink
        tilt = 0.17 * sin(elapsed * 23) * sink
        pose = elapsed < 0.15 ? .down : elapsed < 0.94 ? .scramble(Int(elapsed * 10) & 1) : .getUp
        splash = Splash(level: top, elapsed: elapsed)
        return elapsed >= 1.12
    }

    mutating func travel(to edge: PlayEdge, dt: CGFloat, deep: CGFloat, floor: (CGFloat) -> CGFloat) {
        guard var trip = climb else { return }
        trip.elapsed += dt
        let t = trip.elapsed - trip.delay
        guard t >= 0 else { pose = .stand; climb = trip; return }
        let wall = edge.inside(edge.left + trip.lane)
        let top = floor(wall)
        let dx = wall - trip.from.x
        let dy = top - trip.from.y
        let sign: CGFloat = dx >= 0 ? 1 : -1
        face = sign

        // A descent is one ballistic jump. There are no walking frames in the air.
        if trip.jumpDuration == nil && dy < 18 && trip.ladder == nil {
            let launch: CGFloat = 265
            trip.jumpDuration = (launch + sqrt(launch * launch - 3500 * dy)) / 1750
        }
        if let duration = trip.jumpDuration {
            let f = min(1, t / duration)
            x = trip.from.x + dx * f
            y = trip.from.y + dy * f + 875 * t * max(0, duration - t)
            if f < 1 {
                pose = f < 0.25 ? .cheer : .held(Int(t * 9) & 1)
                tilt = sign * sin(.pi * f) * (top - edge.y > deep ? 0.85 : 0.25)
            } else {
                trip.landingTime += dt
                if land(at: top, depth: top - edge.y, deep: deep, elapsed: trip.landingTime) {
                    climb = nil
                    return
                }
            }
            climb = trip
            return
        }

        // Jump to the foot of the ladder, add the next rung within reach,
        // and lift onto the ledge. Retract the ladder once the feet clear it.
        let approach = min(0.82, abs(dx) / 480)
        let rise = max(0.22, dy / 195)
        if t < approach {
            let f = t / approach
            x = trip.from.x + dx * f
            y = trip.from.y + 875 * t * (approach - t)
            pose = .held(Int(t * 10) & 1)
        } else {
            let f = min(1, (t - approach) / rise)
            let vault = min(1, max(0, (t - approach - rise) / 0.32))
            let built = min(top + 6, trip.from.y + 24 + 10 * ceil(f * dy / 10))
            trip.ladder = Ladder(x: wall, bottom: trip.from.y, top: built, opacity: 1 - vault * vault)
            let beat = Int(t * 10) & 1
            x = wall + CGFloat(beat * 2 - 1) * (1 - vault)
            y = trip.from.y + f * dy + 15 * sin(.pi * vault)
            pose = f < 1 ? .scramble(beat) : vault < 0.8 ? .cheer : .scoop
            if vault == 1 { climb = nil; return }
        }
        climb = trip
    }
}
