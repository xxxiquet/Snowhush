import CoreGraphics
import Foundation

/// Games that take place on the Dock while the window routes and recovery are idle.
struct WinterPlay {
    struct Terrain {
        let treeX: CGFloat?
        let clear: (ClosedRange<CGFloat>, CGFloat, CGFloat) -> Void
    }

    struct Slide {
        let start, end: CGFloat
        var direction: CGFloat { end > start ? 1 : -1 }

        /// Look for a long enough downhill run in the current snow columns.
        /// Individual bumps are allowed, but a large jump or uphill stretch breaks the route.
        static func find(in range: ClosedRange<CGFloat>, snow: (CGFloat) -> CGFloat) -> Self? {
            let step: CGFloat = 12
            let count = Int((range.upperBound - range.lowerBound) / step) + 1
            guard count >= 7 else { return nil }
            let heights = (0..<count).map { snow(range.lowerBound + CGFloat($0) * step) }
            var best = CGFloat.zero
            var route: Self?
            for start in heights.indices where heights[start] >= 16 {
                for direction in [-1, 1] {
                    var previous = heights[start]
                    var uphill: CGFloat = 0
                    for length in 1...19 {
                        let end = start + length * direction
                        guard heights.indices.contains(end) else { break }
                        let h = heights[end]
                        if previous - h > 34 { break }
                        uphill += max(0, h - previous)
                        if uphill > 14 { break }
                        previous = h
                        let drop = heights[start] - h
                        guard length >= 6, drop >= 13 else { continue }
                        let score = drop + CGFloat(length) * 0.9 - uphill * 1.6
                        if score > best {
                            best = score
                            route = Self(start: range.lowerBound + CGFloat(start) * step,
                                         end: range.lowerBound + CGFloat(end) * step)
                        }
                    }
                }
            }
            return route
        }
    }

    private struct Ride {
        let slide: Slide
        let duration: CGFloat
        var time: CGFloat = 0
    }

    enum Flag: Int, CaseIterable {
        case red, green
        var x: CGFloat { self == .red ? -31 : 27 }
        static let foot: CGFloat = 44
    }

    struct Brick {
        let box: CGRect
        let rear: Bool

        var depth: CGFloat { rear ? 5 : 4 }
        var silhouette: CGRect {
            CGRect(x: box.minX, y: box.minY, width: box.width + depth, height: box.height + depth)
        }
    }

    struct Castle {
        static let foundation = -41...45
        static let sampleCount = 44
        static let burial: CGFloat = 6

        let x: CGFloat
        private(set) var snowline: [CGPoint]
        private(set) var base: CGFloat = 0
        var placed: Int = 0
        var age: CGFloat = 0
        private(set) var planted: Set<Flag> = []
        var settling: CGFloat { min(1, max(0, (90 - age) / 10)) }

        init?(x: CGFloat, snow: (CGFloat) -> CGFloat) {
            self.x = x
            snowline = Self.profile(at: x, snow: snow)
            guard ground(with: snowline), let maxY = snowline.map(\.y).max(),
                  maxY - (base + Self.burial) <= 23 else { return nil }
        }

        static func site(width: CGFloat, snow: (CGFloat) -> CGFloat) -> Self? {
            let ideal = width * 0.73
            let minX = max(118, width * 0.30)
            let maxX = width - 49
            for offset in stride(from: CGFloat(0), through: ideal - minX + 16, by: 12) {
                let left = ideal - offset
                if left >= minX, left <= maxX, let fort = Self(x: left, snow: snow) { return fort }
                let right = ideal + offset
                if offset > 0, right <= maxX, let fort = Self(x: right, snow: snow) { return fort }
            }
            return nil
        }

        mutating func followSnow(_ snow: (CGFloat) -> CGFloat) -> Bool {
            ground(with: Self.profile(at: x, snow: snow))
        }

        private static func profile(at x: CGFloat, snow: (CGFloat) -> CGFloat) -> [CGPoint] {
            let lower = CGFloat(foundation.lowerBound), upper = CGFloat(foundation.upperBound)
            return (0..<sampleCount).map { i in
                let offset = lower + (upper - lower) * CGFloat(i) / CGFloat(sampleCount - 1)
                return CGPoint(x: x + offset, y: snow(x + offset))
            }
        }

        private mutating func ground(with profile: [CGPoint]) -> Bool {
            guard let lowest = profile.map(\.y).min(), lowest >= 2.5 else { return false }
            snowline = profile
            base = lowest - Self.burial
            return true
        }

        mutating func plant(_ flag: Flag) { planted.insert(flag) }

        func boxOnSnow(_ box: CGRect) -> CGRect {
            CGRect(x: x + box.minX, y: base + box.minY * settling,
                   width: box.width, height: box.height * settling)
        }

        // Two low wings frame a doorway. The taller rear wall sits behind the two defenders.
        static let bricks: [Brick] = {
            var result: [Brick] = []
            for row in 0..<4 {
                let y = CGFloat(row * 10)
                for col in 0..<5 where row < 3 || col.isMultiple(of: 2) {
                    let x = -37 + CGFloat(col) * 14
                    result.append(Brick(box: CGRect(x: x, y: y + 4, width: 13, height: 9), rear: true))
                }
                for side: CGFloat in [-1, 1] {
                    if row < 2 {
                        for start in [CGFloat(10), 25] {
                            let x = side < 0 ? -start - 14 : start
                            result.append(Brick(box: CGRect(x: x, y: y, width: 14, height: 9), rear: false))
                        }
                    } else if row == 2 {
                        let x: CGFloat = side < 0 ? -40 : 26
                        result.append(Brick(box: CGRect(x: x, y: y, width: 14, height: 9), rear: false))
                    }
                }
            }
            return result
        }()

        var complete: Bool { placed == Self.bricks.count }
        var bounds: CGRect {
            guard placed > 0 else { return CGRect(x: x, y: base, width: 0, height: 0) }
            let shape = Self.bricks.prefix(placed).reduce(CGRect.null) { $0.union($1.silhouette) }
            return boxOnSnow(shape)
        }
    }

    struct Fragment {
        let start, velocity: CGPoint
        let size, spin, life: CGFloat
    }

    enum Game: Int, CaseIterable { case circle, sledding, fort }

    private(set) var activity: Game?
    private(set) var castle: Castle?
    private(set) var slide: Slide?
    private(set) var fragments: [Fragment] = []
    private(set) var collapseTime: CGFloat = 0
    private(set) var projectile: DockGame.Shot?
    private(set) var projectileTime: CGFloat = 0
    private var previousCursor: CGPoint?
    private var elapsed: CGFloat = 0
    private var nextActivity = 0
    private var pause: CGFloat = 4
    private var ringTime: CGFloat = 0
    private var movingToRing = false
    private var buildTime: CGFloat = 0
    private var delayAfterCollapse: CGFloat = 0
    private var finishedJump: Set<Int> = []
    private var riders: [Ride?] = Array(repeating: nil, count: 5)
    private var flagTime: [CGFloat] = [0, 0]
    private var rescue: (rider: Int, x: CGFloat, time: CGFloat)?
    var isPlaying: Bool { activity != nil }

    mutating func interrupt() {
        activity = nil
        slide = nil
        riders = Array(repeating: nil, count: 5)
        projectile = nil
        rescue = nil
        elapsed = 0
        pause = 5
    }

    mutating func resetSite() {
        interrupt()
        castle = nil
        fragments.removeAll()
        previousCursor = nil
    }

    mutating func ready(dt: CGFloat) -> Bool {
        pause -= dt
        return pause <= 0
    }

    mutating func weather(dt: CGFloat, cursor: CGPoint?, snow: (CGFloat) -> CGFloat) {
        collapseTime += dt
        delayAfterCollapse = max(0, delayAfterCollapse - dt)
        if collapseTime >= 1.6 { fragments.removeAll(keepingCapacity: true) }
        defer { previousCursor = cursor }
        guard var fort = castle else { return }
        fort.age += dt
        guard fort.settling > 0 else {
            castle = nil
            return
        }
        guard fort.followSnow(snow) else {
            crumble(fort, direction: 0)
            return
        }
        castle = fort
        guard fort.placed > 0, let cursor, let from = previousCursor else { return }
        let vx = cursor.x - from.x, vy = cursor.y - from.y
        let speed = hypot(vx, vy) / max(dt, 1 / 240)
        guard speed > 320, Self.hits(fort.bounds, from, cursor),
              Castle.bricks.prefix(fort.placed).contains(where: {
                  Self.hits(fort.boxOnSnow($0.silhouette), from, cursor)
              }) else { return }
        crumble(fort, direction: vx >= 0 ? 1 : -1)
    }

    static func hits(_ rect: CGRect, _ a: CGPoint, _ b: CGPoint) -> Bool {
        let delta = CGPoint(x: b.x - a.x, y: b.y - a.y)
        var lower: CGFloat = 0, upper: CGFloat = 1
        for (start, step, low, high) in [(a.x, delta.x, rect.minX, rect.maxX), (a.y, delta.y, rect.minY, rect.maxY)] {
            if abs(step) < 0.001 {
                if start < low || start > high { return false }
                continue
            }
            let t0 = (low - start) / step
            let t1 = (high - start) / step
            lower = max(lower, min(t0, t1))
            upper = min(upper, max(t0, t1))
            if lower > upper { return false }
        }
        return true
    }

    private mutating func crumble(_ fort: Castle, direction: CGFloat) {
        fragments = Castle.bricks.prefix(fort.placed).enumerated().flatMap { i, brick in
            (0..<2).map { chip in
                let t = CGFloat((i * 17 + chip * 31) % 101) / 100
                return Fragment(start: CGPoint(x: fort.x + brick.box.midX, y: fort.base + brick.box.midY * fort.settling),
                                velocity: CGPoint(x: direction * (40 + 125 * t) + brick.box.midX, y: 45 + t * 90),
                                size: chip == 0 ? 6 + t * 6 : 2 + t * 4, spin: (t - 0.5) * 14, life: 0.65 + t * 0.78)
            }
        }
        castle = nil
        projectile = nil
        collapseTime = 0
        delayAfterCollapse = 3.2
        flagTime = [0, 0]
    }

    mutating func play(dt: CGFloat, players: inout [DockGame.Runner], width: CGFloat,
                       snow: (CGFloat) -> CGFloat, terrain: Terrain) -> Bool {
        guard width >= 300, players.count == 5 else { interrupt(); return false }
        if activity == nil {
            let options: [Game] = terrain.treeX == nil ? [.sledding, .fort] : Game.allCases
            activity = options[nextActivity % options.count]
            nextActivity += 1
            elapsed = 0
            ringTime = 0
            movingToRing = false
            buildTime = 0
            finishedJump.removeAll(keepingCapacity: true)
            flagTime = [0, 0]
            if activity == .fort && castle == nil && delayAfterCollapse == 0 {
                castle = Castle.site(width: width, snow: snow)
            }
        }
        elapsed += dt
        let t = elapsed
        switch activity {
        case .circle:
            if let treeX = terrain.treeX,
               circle(beside: treeX, width: width, dt: dt, players: &players, snow: snow) { return true }
        case .sledding:
            if t < 16 { sleds(t: t, dt: dt, width: width, players: &players, snow: snow, terrain: terrain); return true }
        case .fort:
            if t < 27 { build(t: t, dt: dt, width: width, players: &players, snow: snow); return true }
        case nil: break
        }
        interrupt()
        return false
    }

    private static func walk(_ p: inout DockGame.Runner, to x: CGFloat, dt: CGFloat, snow: (CGFloat) -> CGFloat) -> Bool {
        let gap = x - p.x
        let stride = min(abs(gap), 217 * dt)
        if abs(gap) > 0.1 { p.face = gap > 0 ? 1 : -1 }
        p.x += stride * p.face
        p.y = snow(p.x)
        p.distance += stride
        p.pose = stride > 0.05 ? .run(Int(p.distance / 5) & 3) : .stand
        return abs(p.x - x) <= 0.5
    }

    private mutating func circle(beside tree: CGFloat, width: CGFloat, dt: CGFloat,
                                 players: inout [DockGame.Runner], snow: (CGFloat) -> CGFloat) -> Bool {
        let left = max(18, tree + CGFloat(ChristmasTree.extent.z) + 24)
        let radius = min(95, (width - 18 - left) / 2)
        guard radius >= 57 else { return false }
        let center = left + radius
        // Project the circle onto the same snow line. The crossing actors remain
        // full-size sprites on the snow with each runner's original footing.
        var arrived = true
        for i in players.indices {
            let phase = ringTime * 1.32 + 0.27 + CGFloat(i) * 2 * .pi / CGFloat(players.count)
            let x = center + radius * cos(phase)
            if !movingToRing {
                if !Self.walk(&players[i], to: x, dt: dt, snow: snow) { arrived = false }
            } else {
                players[i].x = x
                players[i].y = snow(x)
                players[i].face = sin(phase) > 0 ? -1 : 1
                players[i].pose = .dance(Int(ringTime * 9 + CGFloat(i)) & 3)
            }
        }
        movingToRing = movingToRing || arrived
        if movingToRing { ringTime += dt }
        return ringTime < 10
    }

    private static func duet(t: CGFloat, dt: CGFloat, center: CGFloat, players: inout [DockGame.Runner], snow: (CGFloat) -> CGFloat) {
        let separation = 19 + 6 * cos(t * 3)
        for i in 0..<2 {
            let x = center + (i == 0 ? -separation : separation) + 11 * sin(t * 1.5)
            if walk(&players[i], to: x, dt: dt, snow: snow) {
                players[i].face = i == 0 ? 1 : -1
                players[i].pose = t < 1 ? .wave(Int(t * 7) & 1) : .dance(Int(t * 7 + CGFloat(2 * i)) & 3)
                players[i].y += t < 1 ? 0 : 6 * abs(sin(t * 5 + CGFloat(i)))
            }
        }
    }

    private mutating func sleds(t: CGFloat, dt: CGFloat, width: CGFloat, players: inout [DockGame.Runner],
                                snow: (CGFloat) -> CGFloat, terrain: Terrain) {
        let practice = max(36, (terrain.treeX ?? -120) + CGFloat(ChristmasTree.extent.z) + 32)
        if Int(t) != Int(t - dt) || t <= dt {
            slide = practice < width - 25 ? Slide.find(in: practice...(width - 25), snow: snow) : nil
        }
        let dancing = slide.map { min($0.start, $0.end) < width * 0.41 } == true ? width * 0.79 : width * 0.19
        Self.duet(t: t, dt: dt, center: dancing, players: &players, snow: snow)
        if rescueSledder(dt: dt, players: &players, snow: snow, terrain: terrain) { return }
        for i in 2..<5 {
            guard var ride = riders[i] else {
                guard let slide else {
                    if Self.walk(&players[i], to: width * 0.54 + CGFloat(i - 2) * 36, dt: dt, snow: snow) {
                        players[i].pose = .wave(Int(t * 6 + CGFloat(i)) & 1)
                    }
                    continue
                }
                let waiting = slide.start - slide.direction * CGFloat((i - 2) * 18)
                guard t > 1.4 + CGFloat(i - 2) * 1.08 else {
                    _ = Self.walk(&players[i], to: max(18, min(width - 18, waiting)), dt: dt, snow: snow)
                    continue
                }
                if Self.walk(&players[i], to: slide.start, dt: dt, snow: snow) {
                    let drop = max(13, snow(slide.start) - snow(slide.end))
                    let duration = min(1.95, max(0.7, sqrt(abs(slide.end - slide.start) / (20 + 0.9 * drop))))
                    riders[i] = Ride(slide: slide, duration: duration)
                }
                continue
            }
            ride.time += dt
            if ride.time <= ride.duration {
                let progress = ride.time / ride.duration
                let route = ride.slide
                let x = route.start + (route.end - route.start) * progress * progress
                players[i].x = x
                players[i].y = snow(x) + 4
                players[i].face = route.direction
                players[i].pose = .sled
                players[i].sled = true
                let grade = (snow(x + 5) - snow(x - 5)) / 10
                players[i].tilt = -min(0.36, max(-0.36, atan(grade) * 2 / .pi))
                riders[i] = ride
            } else {
                players[i].x = ride.slide.end
                players[i].y = snow(ride.slide.end)
                players[i].pose = .scoop
                if ride.time < ride.duration + 0.5 {
                    riders[i] = ride
                    if snow(ride.slide.end) > 18 && !finishedJump.contains(i) {
                        finishedJump.insert(i)
                        riders = Array(repeating: nil, count: players.count)
                        rescue = (i, ride.slide.end, 0)
                        return
                    }
                } else {
                    riders[i] = nil
                }
            }
        }
    }

    private mutating func rescueSledder(dt: CGFloat, players: inout [DockGame.Runner], snow: (CGFloat) -> CGFloat,
                                        terrain: Terrain) -> Bool {
        guard var rescue else { return false }
        let x = rescue.x
        rescue.time += dt
        let helper = rescue.rider == 4 ? 3 : rescue.rider + 1
        let victim = rescue.rider
        let observer = 9 - victim - helper
        let near = Self.walk(&players[helper], to: x - 25, dt: dt, snow: snow)
        let waiting = Self.walk(&players[observer], to: x - 47, dt: dt, snow: snow)
        let depth = min(25, snow(x))
        let recovery = min(1, max(0, (rescue.time - 1.1) / 1.05))
        players[victim].y = snow(x) - depth * min(rescue.time * 6, 1) * (1 - recovery)
        players[victim].pose = recovery < 0.67 ? .scramble(Int(rescue.time * 9) & 1) : .getUp
        players[victim].tilt = (1 - recovery) * 0.38
        players[victim].splash = .init(level: snow(x), elapsed: rescue.time)
        if near {
            players[helper].shovel = (rescue.time * 2.4).truncatingRemainder(dividingBy: 1)
            players[helper].pose = .scoop
            players[helper].face = 1
            if Int(rescue.time * 3) != Int((rescue.time - dt) * 3) {
                terrain.clear((x - 11)...(x + 11), 4, 0.08)
            }
        }
        if waiting {
            players[observer].pose = recovery < 0.7 ? .wave(Int(rescue.time * 6) & 1) : .cheer
            players[observer].face = 1
        }
        self.rescue = rescue.time < 2.35 ? rescue : nil
        return true
    }

    private mutating func build(t: CGFloat, dt: CGFloat, width: CGFloat, players: inout [DockGame.Runner],
                                snow: (CGFloat) -> CGFloat) {
        guard var fort = castle else {
            for i in players.indices {
                let x = width * 0.70 + CGFloat(i - 2) * 33
                _ = Self.walk(&players[i], to: x, dt: dt, snow: snow)
                players[i].pose = delayAfterCollapse > 1.6 ? .flinch : .wave(Int(t * 8) & 1)
            }
            if delayAfterCollapse == 0 && Int(t) != Int(t - dt) {
                castle = Castle.site(width: width, snow: snow)
            }
            return
        }
        if !fort.complete {
            Self.duet(t: t, dt: dt, center: width * 0.19, players: &players, snow: snow)
            var onSite = 0
            for i in 2..<5 {
                let step = (t * 0.84 + CGFloat(i) / 3).truncatingRemainder(dividingBy: 1)
                let from = fort.x + CGFloat((i - 3) * 70)
                let target = step < 0.39 ? from : fort.x + CGFloat((i - 3) * 46)
                if Self.walk(&players[i], to: target, dt: dt, snow: snow) {
                    players[i].pose = step < 0.39 ? .scoop : step < 0.88 ? .brick : .pack(0)
                } else if step >= 0.39 { players[i].pose = .brick }
                if abs(players[i].x - fort.x) < 95 { onSite += 1 }
            }
            if onSite >= 2 {
                buildTime += dt
                let placed = min(Castle.bricks.count, Int(buildTime * 4.2))
                fort.placed = max(fort.placed, placed)
                fort.age = 0
                castle = fort
            }
            return
        }

        // The two defenders bring a pennant up to each corner before the match.
        if fort.planted.count < Flag.allCases.count {
            for flag in Flag.allCases where !fort.planted.contains(flag) {
                let i = flag.rawValue + 2
                let ready = Self.walk(&players[i], to: fort.x + flag.x, dt: dt, snow: snow)
                players[i].carryingFlag = flag
                if ready {
                    flagTime[flag.rawValue] += dt
                    players[i].y = snow(players[i].x) + 10 * min(1, flagTime[flag.rawValue] / 0.4)
                    players[i].pose = flagTime[flag.rawValue] < 0.55 ? .windup : .cheer
                    if flagTime[flag.rawValue] > 0.85 {
                        fort.plant(flag)
                        players[i].carryingFlag = nil
                    }
                }
            }
            castle = fort
            return
        }

        // A pair fits behind the parapet. The rest take turns throwing from outside.
        for i in 2..<4 {
            let x = fort.x + (i == 2 ? -14 : 14)
            if Self.walk(&players[i], to: x, dt: dt, snow: snow) {
                let duck = (t + CGFloat(i) * 0.19).truncatingRemainder(dividingBy: 2) < 1
                players[i].pose = duck ? .scoop : .cheer
                players[i].y = max(snow(players[i].x), fort.base + (duck ? 5 : 12))
                players[i].face = -1
            }
        }
        let attackers = [0, 1, 4]
        let cycle = t.truncatingRemainder(dividingBy: 1.75)
        let thrower = attackers[Int(t / 1.75) % attackers.count]
        for (index, i) in attackers.enumerated() {
            let x = max(18, fort.x - 65 - CGFloat(index * 28))
            if Self.walk(&players[i], to: x, dt: dt, snow: snow) {
                players[i].face = 1
                players[i].pose = i != thrower ? .stand : cycle < 0.52 ? .pack(0) : cycle < 0.66 ? .windup : .thrown
                if i == thrower && cycle >= 0.66 && cycle - dt < 0.66 {
                    let p = players[i]
                    projectile = DockGame.Shot(start: CGPoint(x: p.x + 8, y: p.y + 27),
                                               end: CGPoint(x: fort.x - 16, y: fort.base + 29), duration: 0.56)
                    projectileTime = 0
                }
            }
        }
        if let shot = projectile {
            projectileTime += dt
            if projectileTime > shot.duration + 0.22 { projectile = nil }
        }
    }

}
