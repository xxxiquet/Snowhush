// Adapted from Sugrob v1.9 People.runFight, throwShot, cursorPoke and tryWave, MIT © 2026 niazlv.
// Coordinates are relative to the Dock, positive Y up. Windows can extend past either end.
import AppKit

struct DockGame {
    struct Runner {
        var x: CGFloat
        var y: CGFloat = 0
        var sled = false
        var carryingFlag: WinterPlay.Flag?
        var face: CGFloat
        var pose = PlayPose.climb
        var distance: CGFloat = 0
        var pokeCooldown: CGFloat = 0
        var waveCooldown: CGFloat = 0
        var tilt: CGFloat = 0
        var climb: Climb?
        var drop: Drop?
        var splash: Splash?

        struct Drop {
            var speed: CGFloat = 0
            var landed: CGFloat = 0
            var support: PlayEdge?
        }
        var shovel: CGFloat?
    }

    struct Shot {
        let start, end: CGPoint
        let duration: CGFloat
        func point(at seconds: CGFloat) -> CGPoint {
            let t = min(max(seconds, 0), duration)
            let f = t / duration
            return CGPoint(x: start.x + (end.x - start.x) * f,
                           y: start.y + (end.y - start.y) * f + 450 * t * (duration - t))
        }
    }

    enum Phase { case arrive, run, scoop, pack, windup, flight, reaction, knocked, wave, visitTree }
    private(set) var winter = WinterPlay()
    private(set) var phase: Phase = .arrive
    private(set) var players: [Runner]
    private(set) var shot: Shot?
    private(set) var time: CGFloat = 0
    private(set) var turn = 0
    private var goals: [CGFloat] = []
    private(set) var toss: PlayerToss?
    var visitsTree = false
    private(set) var edge: PlayEdge?
    private var path: PlayEdge { edge ?? PlayEdge(id: 0, left: 0, right: width, y: 0) }
    private var roamingTime: CGFloat = 0
    private var rescueTime: CGFloat = 0
    private var groundRescue: PlayEdge?
    private var deepSnow: CGFloat = 90
    var falling: Bool { players.contains { $0.drop != nil } }
    private var traveling: Bool { players.contains { $0.climb != nil } }
    private var nextWindow = 0
    private var rally = 0
    private var visiting = false
    private(set) var nudgedTree = false
    private var dodge = false
    private var previousCursor: CGPoint?
    private var still: CGFloat = 0
    private var waving = 0
    private var fallDirection: CGFloat = 1
    private(set) var reply: CGPoint?
    private var target: Int { (turn + 1) % players.count }
    private(set) var width: CGFloat
    var ball: CGPoint? { phase == .flight ? shot?.point(at: time) : nil }

    init(width: CGFloat, count: Int = 5) {
        self.width = width
        players = (0..<count).map { i in
            let x = 18 + (width - 36) * CGFloat(i) / CGFloat(count - 1)
            return Runner(x: x, y: -38, face: i * 2 < count ? 1 : -1)
        }
    }

    // A minimized window can add an icon and shift the Dock mid-fall.
    mutating func shiftOrigin(from old: CGPoint, to new: CGPoint) {
        resetCursor()
        let dx = old.x - new.x, dy = old.y - new.y
        guard falling || edge != nil || toss != nil else { return }
        for i in players.indices where players[i].drop != nil || i == toss?.id {
            players[i].x += dx
            players[i].y += dy
        }
        if var active = toss, active.stage != .digging || edge == nil {
            active.position.x += dx
            active.position.y += dy
            active.impact.x += dx
            active.impact.y += dy
            toss = active
        }
    }

    mutating func resize(to newWidth: CGFloat) {
        guard width != newWidth else { return }
        winter.resetSite()
        if edge != nil || traveling || falling || toss != nil {
            width = newWidth
            return
        }
        let scale = (newWidth - 36) / (width - 36)
        func scaled(_ x: CGFloat) -> CGFloat { 18 + (x - 18) * scale }
        for i in players.indices { players[i].x = scaled(players[i].x) }
        goals = goals.map(scaled)
        resetCursor()
        if let point = reply { reply = CGPoint(x: scaled(point.x), y: point.y) }
        if let shot {
            let from = players[turn]
            self.shot = Shot(start: CGPoint(x: from.x + 6 * from.face, y: shot.start.y),
                             end: CGPoint(x: scaled(shot.end.x), y: shot.end.y), duration: shot.duration)
        }
        width = newWidth
    }

    mutating func resetCursor() {
        previousCursor = nil
        still = 0
    }

    private mutating func next(_ phase: Phase) {
        self.phase = phase
        time = 0
    }

    private mutating func startRun() {
        let span = path.span - 36
        let gap = min(span, CGFloat.random(in: 175...395), max(44, span * 0.83))
        let margin = (span - gap) / 2
        let center = path.left + path.span / 2 + CGFloat.random(in: -margin...margin)
        let middle = center + CGFloat.random(in: -0.13...0.13) * max(0, gap - 44)
        goals = players.indices.map { i in
            let progress = CGFloat(i) / CGFloat(players.count - 1)
            return center - gap / 2 + gap * progress + (middle - center) * sin(progress * .pi)
        }
        visiting = edge == nil && visitsTree && width > 260 && rally % 3 == 0
        rally += 1
        if visiting { goals = players.indices.map { 18 + CGFloat($0) * 55 } }
        next(.run)
    }

    // Test the whole motion between frames so a fast swipe cannot skip a 20-point sprite.
    private func crossed(_ p: Runner, from a: CGPoint, to b: CGPoint) -> Bool {
        let dx = b.x - a.x, dy = b.y - a.y
        guard dx != 0 || dy != 0 else { return false }
        let t = min(1, max(0, ((p.x - a.x) * dx + (p.y + 16 - a.y) * dy) / (dx * dx + dy * dy)))
        return abs(a.x + t * dx - p.x) <= 11 && abs(a.y + t * dy - p.y - 16) <= 18
    }

    private mutating func interact(_ cursor: CGPoint?, dt: CGFloat) {
        defer { previousCursor = cursor }
        guard let cursor, let previousCursor, dt > 0 else { still = 0; return }
        let speed = hypot(cursor.x - previousCursor.x, cursor.y - previousCursor.y) / dt
        still = speed < 30 ? still + dt : 0
        guard phase != .arrive, phase != .knocked else { return }
        if speed > 500, let hit = players.indices.first(where: {
            players[$0].pokeCooldown <= 0 && crossed(players[$0], from: previousCursor, to: cursor)
        }) {
            winter.interrupt()
            players[hit].pokeCooldown = 2.5
            fallDirection = cursor.x >= previousCursor.x ? 1 : -1
            turn = hit
            shot = nil
            reply = cursor
            next(.knocked)
        } else if still > 0.7, phase == .run, reply == nil, !winter.isPlaying {
            guard let closest = players.indices.min(by: {
                abs(players[$0].x - cursor.x) < abs(players[$1].x - cursor.x)
            }) else { return }
            let p = players[closest]
            if p.waveCooldown <= 0, abs(cursor.x - p.x) < 90, abs(cursor.y - p.y - 16) < 90 {
                waving = closest
                players[waving].waveCooldown = 30
                next(.wave)
            }
        }
    }

    mutating func grab(_ id: Int, at mouse: CGPoint, now: TimeInterval) {
        guard toss == nil, phase != .arrive, players.indices.contains(id) else { return }
        let p = players[id]
        winter.interrupt()
        players[id].climb = nil
        players[id].drop = nil
        rescueTime = 0
        toss = PlayerToss(id: id, feet: CGPoint(x: p.x, y: p.y), mouse: mouse, now: now)
        shot = nil
        reply = nil
        visiting = false
        resetCursor()
        next(.run)
    }

    mutating func drag(to point: CGPoint, now: TimeInterval) { toss?.move(to: point, at: now) }
    mutating func drop(now: TimeInterval) { toss?.release(at: now) }

    private mutating func run(_ i: Int, to goal: CGFloat, dt: CGFloat, snow: (CGFloat) -> CGFloat, hurry: Bool = false) {
        let dx = goal - players[i].x
        let speed = hurry ? 320 : min(205, max(90, width * 0.25))
        let step = min(abs(dx), speed * dt)
        players[i].face = dx > 0 ? 1 : -1
        players[i].x += step * players[i].face
        players[i].y = snow(players[i].x)
        players[i].distance += step
        players[i].pose = .run(Int(players[i].distance / 6) & 3)
    }

    private mutating func relocate(to destination: PlayEdge?, except id: Int? = nil) {
        winter.interrupt()
        edge = destination
        suddenTravel = 0
        roamingTime = 0
        shot = nil
        reply = nil
        resetCursor()
        startRun()
        let route = path
        for i in players.indices where i != id && players[i].drop == nil {
            players[i].climb = Runner.Climb(players[i], edge: route, index: i)
        }
    }

    private mutating func loseSupport() {
        if toss?.stage == .digging { toss?.fall() }
        edge = nil
        roamingTime = 0
        shot = nil
        reply = nil
        resetCursor()
        for i in players.indices where i != toss?.id {
            players[i].climb = nil
            players[i].drop = Runner.Drop()
        }
        next(.run)
    }

    private mutating func advanceFalls(dt: CGFloat, edges: [PlayEdge],
                                       landing: (CGFloat, CGFloat) -> (surface: CGFloat, depth: CGFloat)) {
        var ready = true
        for i in players.indices {
            guard var drop = players[i].drop else { continue }
            let x = players[i].x, y = players[i].y
            let hit = PlayEdge.contact(x: x, below: y, edges: edges, base: landing(x, y))
            let nextY = y - drop.speed * dt - 875 * dt * dt
            if nextY > hit.surface && (drop.landed == 0 || drop.support?.id != hit.edge?.id || y - hit.surface > 3) {
                drop.speed += 1750 * dt
                drop.landed = 0
                drop.support = nil
                players[i].y = nextY
                players[i].pose = .held(Int(drop.speed / 180) & 1)
                players[i].tilt = players[i].face * min(0.35, drop.speed / 2700)
            } else {
                drop.landed += dt
                drop.support = hit.edge
                drop.speed = 0
                if !players[i].land(at: hit.surface, depth: hit.depth, deep: deepSnow, elapsed: drop.landed) {
                    ready = false
                }
            }
            players[i].drop = drop
            if drop.landed < 0.4 { ready = false }
        }
        guard ready else { return }
        // Regroup only after everyone has actually landed. A lower sill can catch
        // just one of the three. The others climb to that player from the ground.
        if toss == nil {
            edge = players.compactMap { $0.drop?.support }.first
            startRun()
        }
        let route = path
        for i in players.indices {
            guard let drop = players[i].drop else { continue }
            players[i].drop = nil
            if drop.support?.id != edge?.id || !route.contains(players[i].x) || players[i].y < 0 {
                players[i].climb = Runner.Climb(players[i], edge: route, index: i)
            }
        }
    }

    private var suddenTravel: CGFloat = 0

    private mutating func followWindow(_ edges: [PlayEdge], dt: CGFloat) {
        guard let old = edge else { return }
        guard let moved = edges.filter({ $0.id == old.id }).min(by: {
            abs($0.left - old.left) < abs($1.left - old.left)
        }) else {
            loseSupport()
            return
        }
        let dx = moved.left - old.left, dy = moved.y - old.y
        // A disappearing, snapped or suddenly shrinking window cannot carry its riders.
        suddenTravel = max(0, suddenTravel - 1150 * dt) + max(abs(dx), abs(dy))
        if suddenTravel > 85 || old.span - moved.span > 60 {
            suddenTravel = 0
            loseSupport()
            return
        }
        edge = moved
        guard dx != 0 || dy != 0 || moved.right != old.right else { return }
        for i in players.indices where players[i].climb == nil && i != toss?.id {
            players[i].x = moved.inside(players[i].x + dx)
        }
        goals = goals.map { moved.inside($0 + dx) }
        if toss?.stage == .digging, var active = toss {
            active.impact.x = min(moved.right, max(moved.left, active.impact.x + dx))
            active.impact.y += dy
            active.position.y += dy
            active.position.x = active.impact.x
            toss = active
        }
        if let shot {
            func shifted(_ p: CGPoint) -> CGPoint {
                CGPoint(x: moved.inside(p.x + dx), y: p.y + dy)
            }
            self.shot = Shot(start: shifted(shot.start), end: shifted(shot.end), duration: shot.duration)
        }
    }

    private mutating func rescue(_ active: inout PlayerToss, dt: CGFloat,
                                 snow: (CGFloat) -> CGFloat, dig: (CGPoint, CGWindowID?) -> Void) {
        let buried = active.stage == .digging && active.depth > 0
        let oldTime = rescueTime
        rescueTime += dt
        var waiting = false
        let route = groundRescue ?? path
        let selected = edge
        func floor(_ x: CGFloat) -> CGFloat { selected?.height(x) ?? snow(x) }
        let center = route.inside(active.position.x)
        for i in players.indices where i != active.id {
            if players[i].drop != nil { waiting = true; continue }
            if players[i].climb != nil {
                players[i].travel(to: route, dt: dt, deep: deepSnow, floor: floor)
                waiting = true
                continue
            }
            let order = (i - active.id + players.count) % players.count - 1
            let side: CGFloat = order.isMultiple(of: 2) ? -1 : 1
            let gap: CGFloat = buried ? 23 + CGFloat(order / 2) * 16 : min(42 + CGFloat(order / 2) * 16, route.span / 3)
            var goal = route.inside(center + side * gap)
            if buried && abs(goal - active.position.x) < 16 {
                goal = route.inside(center - side * 2 * gap)
            }
            players[i].y = floor(players[i].x)
            if abs(players[i].x - goal) > 3 {
                run(i, to: goal, dt: dt, snow: floor, hurry: buried)
                waiting = true
            } else {
                players[i].face = active.position.x >= players[i].x ? 1 : -1
                if buried {
                    let offset = CGFloat(i) / 3
                    let stroke = rescueTime * 2 + offset
                    let f = stroke - stroke.rounded(.down)
                    players[i].shovel = f
                    players[i].pose = f < 0.5 ? .scoop : .getUp
                    if Int(stroke) != Int(oldTime * 2 + offset) {
                        dig(active.impact, selected?.id)
                    }
                } else {
                    players[i].pose = active.stage == .returning ? .cheer : .wave(Int(rescueTime * 7) & 1)
                }
            }
        }
        active.waitForHelp = buried && waiting && rescueTime < 10
    }

    mutating func advance(dt: CGFloat, cursor: CGPoint? = nil,
                          bounds: CGRect = .zero, edges: [PlayEdge] = [],
                          terrain: WinterPlay.Terrain? = nil,
                          dig: (CGPoint, CGWindowID?) -> Void = { _, _ in },
                          landing: (CGFloat, CGFloat) -> (surface: CGFloat, depth: CGFloat) = { _, _ in (0, 0) },
                          snow dockHeight: (CGFloat) -> CGFloat) {
        nudgedTree = false
        if terrain != nil { winter.weather(dt: dt, cursor: cursor, snow: dockHeight) }
        if bounds.height > 0 { deepSnow = (bounds.height + 35) * 0.1 }
        followWindow(edges, dt: dt)
        for i in players.indices {
            players[i].pokeCooldown = max(0, players[i].pokeCooldown - dt)
            players[i].waveCooldown = max(0, players[i].waveCooldown - dt)
            players[i].tilt = 0
            players[i].shovel = nil
            players[i].splash = nil
            players[i].sled = false
            players[i].carryingFlag = nil
        }
        if falling {
            advanceFalls(dt: dt, edges: edges, landing: landing)
            if toss == nil { return }
        }
        let selected = edge
        func snow(_ x: CGFloat) -> CGFloat { selected?.height(x) ?? dockHeight(x) }
        if var active = toss {
            let previous = active.stage
            var contact: PlayEdge?
            let finished = active.step(dt: dt, bounds: bounds, width: width, landing: { x, y in
                if previous == .digging {
                    if let selected {
                        let top = selected.height(x)
                        return (top, top - selected.y)
                    }
                    return landing(x, y)
                }
                let hit = PlayEdge.contact(x: x, below: y, edges: edges, base: landing(x, y))
                contact = hit.edge
                return (hit.surface, hit.depth)
            }, snow: dockHeight)
            let id = active.id
            if previous == .flight && active.stage == .digging {
                rescueTime = 0
                active.stayOnWindow = contact != nil
                if contact?.id != edge?.id || contact?.left != edge?.left {
                    relocate(to: contact, except: id)
                }
            }
            if previous == .flight && active.stage == .digging && contact == nil && active.depth > 0
                && (!path.contains(active.impact.x) || active.impact.y < 0) {
                let x = active.impact.x
                let low = max(bounds.minX - 16, min(x - 70, bounds.maxX - 124))
                let bank = PlayEdge(id: 0, left: low, right: low + 140, y: active.impact.y)
                groundRescue = bank
                for i in players.indices where i != id {
                    players[i].climb = Runner.Climb(players[i], edge: bank, index: i)
                }
            }
            if groundRescue != nil && active.stage == .returning {
                groundRescue = nil
                relocate(to: nil, except: id)
            }
            players[id].x = active.position.x
            players[id].y = active.position.y
            players[id].tilt = active.tilt
            players[id].pose = active.pose
            let ground = groundRescue != nil
            rescue(&active, dt: dt, snow: { x in
                ground ? landing(x, bounds.maxY).surface : dockHeight(x)
            }, dig: dig)
            toss = finished ? nil : active
            if finished {
                players[id].pokeCooldown = 1.5
                players[id].x = path.inside(players[id].x)
                turn = id
                roamingTime = 0
                startRun()
            }
            return
        }
        if traveling {
            let route = path
            for i in players.indices {
                if players[i].climb != nil {
                    players[i].travel(to: route, dt: dt, deep: deepSnow, floor: snow)
                } else if abs(players[i].x - goals[i]) > 1 {
                    run(i, to: goals[i], dt: dt, snow: snow)
                } else {
                    players[i].pose = .stand
                    players[i].y = snow(players[i].x)
                }
            }
            return
        }
        interact(cursor, dt: dt)
        if let terrain, edge == nil, phase != .arrive {
            let ready = winter.isPlaying || winter.ready(dt: dt)
            if winter.isPlaying || (phase == .run && reply == nil && ready) {
                if winter.play(dt: dt, players: &players, width: width, snow: dockHeight, terrain: terrain) { return }
                startRun()
            }
        }
        roamingTime += dt
        if phase == .run, reply == nil, !edges.isEmpty, roamingTime >= (edge == nil ? 7 : 20) {
            let destinations = edges.filter { $0.id != selected?.id }
            let back = selected != nil && (destinations.isEmpty || nextWindow % 3 == 0)
            let destination = back ? nil : destinations[nextWindow % destinations.count]
            nextWindow += 1
            relocate(to: destination)
            return
        }
        time += dt
        let other = target
        if reply != nil, let cursor, phase != .flight, phase != .reaction { reply = cursor }
        let aimX = reply?.x ?? players[other].x
        for i in players.indices {
            let lookAt = i == turn ? aimX : players[turn].x
            players[i].face = lookAt >= players[i].x ? 1 : -1
            players[i].pose = .stand
            players[i].y = snow(players[i].x)
        }
        switch phase {
        case .knocked:
            let progress = min(1, time / 0.18, max(0, (1.24 - time) / 0.25))
            players[turn].tilt = progress * fallDirection
            players[turn].face = fallDirection
            players[turn].pose = time < 1.17 ? .down : .getUp
            if time >= 1.42 { next(.scoop) }
        case .wave:
            if let cursor { players[waving].face = cursor.x >= players[waving].x ? 1 : -1 }
            players[waving].pose = .wave(Int(time * 7) & 1)
            if time >= 0.85 { next(.run) }
        case .arrive:
            // Peek over the lip, pause, vault up and compress on landing. Stagger both arrivals.
            for i in players.indices {
                let t = max(0, time - CGFloat(i) * 0.34)
                let peek = min(1, t / 0.45)
                let leap = min(1, max(0, (t - 0.78) / 0.54))
                let ease = peek * peek * (3 - 2 * peek)
                if leap < 1 {
                    players[i].y = -38 + 18 * ease + (20 + players[i].y) * leap + 13 * sin(.pi * leap)
                }
                players[i].pose = t < 0.78 ? .climb : t < 1.32 ? .cheer : t < 1.48 ? .scoop : .stand
            }
            if time >= 2.25 + 0.34 * CGFloat(max(0, players.count - 3)) { startRun() }
        case .run:
            var running = false
            for i in players.indices {
                let dx = goals[i] - players[i].x
                guard abs(dx) > 0.5 else { continue }
                running = true
                run(i, to: goals[i], dt: dt, snow: snow)
            }
            if !running { next(visiting ? .visitTree : .scoop) }
        case .visitTree:
            players[0].face = -1
            players[0].pose = time < 0.3 ? .scoop : .wave(Int(time * 8) & 1)
            nudgedTree = time >= 0.45 && time - dt < 0.45
            for i in players.indices.dropFirst() {
                players[i].face = -1
                players[i].pose = time > 0.5 ? .cheer : .stand
            }
            if time >= 1.5 { next(.scoop) }
        case .scoop:
            players[turn].pose = .scoop
            if time >= 0.45 { next(.pack) }
        case .pack:
            players[turn].pose = .pack(Int(time * 9) & 1)
            if time >= 0.4 { next(.windup) }
        case .windup:
            players[turn].pose = .windup
            if time >= 0.22 {
                let p = players[turn], q = players[other]
                let start = CGPoint(x: p.x + 6 * p.face, y: p.y + 28)
                dodge = reply == nil && Int.random(in: 0..<4) == 0
                var aim = CGPoint(x: q.x, y: q.y + (dodge ? 33 : 18))
                if let reply {
                    // The ball stays in the play area even when the pointer leaves the Dock.
                    aim = CGPoint(x: min(path.right - 4, max(path.left + 4, reply.x)),
                                  y: min(p.y + 120, max(p.y + 5, reply.y)))
                }
                let duration = min(0.82, max(0.42, abs(aim.x - start.x) / 260))
                shot = Shot(start: start, end: aim, duration: duration)
                next(.flight)
            }
        case .flight:
            guard let shot else { startRun(); return }
            if time < 0.3 { players[turn].pose = .thrown }
            if dodge && time > shot.duration - 0.22 { players[other].pose = .scoop }
            if time >= shot.duration { next(.reaction) }
        case .reaction:
            if reply == nil { players[other].pose = dodge ? .cheer : (time < 0.34 ? .flinch : .stand) }
            if !dodge && time > 0.16 { players[turn].pose = .cheer }
            if time >= 0.65 {
                turn = other
                shot = nil
                reply = nil
                startRun()
            }
        }
    }
}
