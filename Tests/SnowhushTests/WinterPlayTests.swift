import AppKit
import XCTest
@testable import Snowhush

final class WinterPlayTests: XCTestCase {
    let width: CGFloat = 820
    let tree: CGFloat = -47

    func actors() -> [DockGame.Runner] {
        (0..<5).map { DockGame.Runner(x: 18 + CGFloat($0 * 160), face: 1, pose: .stand) }
    }

    func testRingStartsRightOfTreeEvenWhileSnowKeepsRising() {
        var play = WinterPlay()
        var players = actors()
        var drift: CGFloat = 126
        var sawAllFive = false
        var sawCrossing = false
        let terrain = WinterPlay.Terrain(treeX: tree) { _, _, _ in
            XCTFail("The dance should not wait for or start snow clearing")
        }
        let treeEdge = tree + CGFloat(ChristmasTree.extent.z)
        for _ in 0..<900 {
            drift += 0.025
            let slope: (CGFloat) -> CGFloat = { x in drift + 15 * sin(x / 40) }
            let going = play.play(dt: 1/60, players: &players, width: width, snow: slope, terrain: terrain)
            XCTAssertTrue(players.allSatisfy { $0.shovel == nil })
            if players.allSatisfy({ if case .dance = $0.pose { return true }; return false }) {
                for player in players {
                    XCTAssertGreaterThan(player.x - 12, treeEdge)
                    XCTAssertEqual(player.y, slope(player.x), accuracy: 0.01)
                }
                for i in players.indices {
                    for j in players.indices where j > i {
                        if abs(players[i].x - players[j].x) < 3 { sawCrossing = true }
                    }
                }
                sawAllFive = true
            }
            if !going { break }
        }
        XCTAssertTrue(sawAllFive && sawCrossing)
    }

    private func naturalDrift(_ x: CGFloat) -> CGFloat {
        max(36, 76 - 0.31 * abs(x - 390))
    }

    func testSlideNeedsAnExistingSlopeAndCanFaceEitherWay() throws {
        XCTAssertNil(WinterPlay.Slide.find(in: 90...800) { _ in 52 })
        XCTAssertNil(WinterPlay.Slide.find(in: 90...800) { $0 < 380 ? 110 : 14 })
        let right = try XCTUnwrap(WinterPlay.Slide.find(in: 275...795, snow: naturalDrift))
        XCTAssertEqual(right.direction, 1)
        XCTAssertGreaterThan(naturalDrift(right.start) - naturalDrift(right.end), 30)
        let left = try XCTUnwrap(WinterPlay.Slide.find(in: 25...545) { self.naturalDrift(820 - $0) })
        XCTAssertEqual(left.direction, -1)

        var play = WinterPlay()
        var players = actors()
        let flat = WinterPlay.Terrain(treeX: nil) { _, _, _ in
            XCTFail("A level snowbank must not trigger construction of another hill")
        }
        for _ in 0..<850 {
            _ = play.play(dt: 1/60, players: &players, width: width, snow: { _ in 52 }, terrain: flat)
            XCTAssertFalse(players.contains(where: \.sled))
        }
    }

    func testSledRescueDigsRealSnowColumns() throws {
        let sim = SnowSimulation(width: 720, height: 500, intensity: 1)
        let shelf = CGRect(x: 70, y: 8, width: 580, height: 52)
        sim.updateWindows([WindowSurface(id: 92, frame: shelf, blockers: [], cover: [],
                                         cornerRadius: 16, cornerExponent: 2.5, isDock: true, sweeps: false)], interval: 0.1)
        let layer = try XCTUnwrap(sim.dockSnow)
        layer.replace(heights: Array(repeating: 60, count: layer.count))
        layer.refreshTop()
        sim.clearPlaySnow(in: 110...260, above: 68, fraction: 0.08)
        XCTAssertEqual(layer.heights[layer.clampedIndex(at: 190)], 55.2, accuracy: 0.01)
        XCTAssertEqual(layer.heights[layer.clampedIndex(at: 560)], 60)
        for _ in 0..<90 { sim.clearPlaySnow(in: 110...260, above: 68, fraction: 0.08) }
        XCTAssertEqual(sim.walkingHeight(at: 190, shelf: 60), 68, accuracy: 0.1)
        XCTAssertEqual(sim.walkingHeight(at: 560, shelf: 60), 120, accuracy: 0.1)
    }

    func testGroupsDanceSledAndDefendWithTwoPlayers() {
        var play = WinterPlay()
        var players = actors()
        let terrain = WinterPlay.Terrain(treeX: tree) { _, _, _ in }
        var stagedSled = false
        var previousSled: CGPoint?
        var completedCastle = false
        var defended = false
        var duet = false
        var carriedFlags = Set<WinterPlay.Flag>()
        for _ in 0..<4500 {
            for i in players.indices {
                players[i].sled = false
                players[i].carryingFlag = nil
            }
            play.weather(dt: 1/60, cursor: nil, snow: naturalDrift)
            _ = play.play(dt: 1/60, players: &players, width: width, snow: naturalDrift, terrain: terrain)
            carriedFlags.formUnion(players.compactMap(\.carryingFlag))
            if play.activity == .sledding {
                if let p = players.dropFirst(2).first(where: \.sled) {
                    XCTAssertEqual(p.y, naturalDrift(p.x) + 4, accuracy: 0.01)
                    if let prev = previousSled, abs(p.x - prev.x) > 30 && p.y < prev.y - 5 { stagedSled = true }
                    if previousSled == nil { previousSled = CGPoint(x: p.x, y: p.y) }
                }
                duet = duet || players.prefix(2).allSatisfy {
                    if case .dance = $0.pose { return true }
                    return false
                }
            }
            if play.castle?.complete == true { completedCastle = true }
            if let fort = play.castle, fort.complete, play.projectile != nil {
                defended = true
                let inside = players.filter { abs($0.x - fort.x) < 23 }
                XCTAssertLessThanOrEqual(inside.count, 2)
                if inside.count == 2 { break }
            }
        }
        XCTAssertEqual(carriedFlags, [.red, .green])
        XCTAssertEqual(play.castle?.planted, [.red, .green])
        XCTAssertTrue(stagedSled, "A sled should travel down the existing slope")
        XCTAssertTrue(duet, "The other pair should be able to dance while the sledders take turns")
        XCTAssertTrue(completedCastle && defended)
    }

    func testFortFollowsTheLowestSnowAcrossBothEdges() throws {
        let scene = SnowSimulation(width: 720, height: 500, intensity: 1)
        let shelf = CGRect(x: 70, y: 8, width: 580, height: 52)
        scene.updateWindows([WindowSurface(id: 92, frame: shelf, blockers: [], cover: [],
                                           cornerRadius: 16, cornerExponent: 2.5, isDock: true, sweeps: false)], interval: 0.1)
        let layer = try XCTUnwrap(scene.dockSnow)
        let snow: (CGFloat) -> CGFloat = { scene.walkingHeight(at: $0, shelf: 60) - 60 }
        let x: CGFloat = 490
        layer.replace(heights: (0..<layer.count).map { i in
            23 + max(-11, min(11, (layer.centerX(i) - Float(x)) * 0.25))
        })
        var fort = try XCTUnwrap(WinterPlay.Castle(x: x, snow: snow))
        let lowest = try XCTUnwrap(fort.snowline.map(\.y).min())
        XCTAssertLessThan(lowest, snow(x) - 7)
        XCTAssertEqual(fort.base + WinterPlay.Castle.burial, lowest, accuracy: 0.01)
        XCTAssertEqual(fort.snowline.count, 44)
        XCTAssertEqual(fort.snowline.first?.x, x - 41)
        XCTAssertEqual(fort.snowline.last?.x, x + 45)
        for point in fort.snowline {
            XCTAssertEqual(point.y, snow(point.x), accuracy: 0.01)
            XCTAssertLessThanOrEqual(fort.base + 4, point.y - 2)
        }

        // A one-sided scoop exposes the right edge even though the middle stays snowy.
        var shorter = layer.heights
        shorter[layer.clampedIndex(at: Float(x + 43))] = 0
        shorter[layer.clampedIndex(at: Float(x + 45))] = 0
        layer.replace(heights: shorter)
        XCTAssertGreaterThan(snow(x), 18)
        XCTAssertFalse(fort.followSnow(snow))
        XCTAssertNil(WinterPlay.Castle(x: x, snow: snow))
        XCTAssertNil(WinterPlay.Castle.site(width: 600) { _ in 0 })
    }

    @MainActor
    func testFortDrawingClipsToUnevenSnowLine() throws {
        var play = WinterPlay()
        var players = actors()
        let center = width * 0.73
        let snow: (CGFloat) -> CGFloat = { x in max(15, min(30, 22 + (x - center) * 0.17)) }
        let terrain = WinterPlay.Terrain(treeX: nil) { _, _, _ in }
        for _ in 0..<3950 {
            play.weather(dt: 1/60, cursor: nil, snow: snow)
            _ = play.play(dt: 1/60, players: &players, width: width, snow: snow, terrain: terrain)
            if play.castle?.planted.count == 2 { break }
        }
        let castle = try XCTUnwrap(play.castle)
        XCTAssertEqual(castle.x, center, accuracy: 0.1)
        let w = 128, h = 100
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0))
        let graphics = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: bitmap))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = graphics
        let ctx = graphics.cgContext
        ctx.clear(CGRect(x: 0, y: 0, width: w, height: h))
        ctx.translateBy(x: CGFloat(w / 2) - castle.x, y: 0)
        WinterPlayDrawing.scenery(play, in: ctx)
        WinterPlayDrawing.foreground(play, in: ctx)
        ctx.flush()

        func alpha(_ x: Int, _ y: Int) -> CGFloat {
            bitmap.colorAt(x: x, y: h - 1 - y)?.alphaComponent ?? 0
        }
        for offset in [-32, 34] {
            let x = w / 2 + offset
            let snowTop = Int(snow(castle.x + CGFloat(offset)))
            XCTAssertEqual(alpha(x, snowTop - 4), 0, accuracy: 0.01)
            let overlap = (snowTop - 2...snowTop + 1).map { alpha(x, $0) }.max() ?? 0
            XCTAssertGreaterThan(overlap, 0.8, "The wall must touch the snow at both edges")
        }
    }

    @MainActor
    func testFortDrawsThenBreaksOnFastSwipe() throws {
        var play = WinterPlay()
        var players = actors()
        let terrain = WinterPlay.Terrain(treeX: nil) { _, _, _ in }
        for _ in 0..<4000 {
            _ = play.play(dt: 1/60, players: &players, width: width, snow: { _ in 8 }, terrain: terrain)
            if play.castle?.planted.count == 2 { break }
        }
        let castle = try XCTUnwrap(play.castle)
        XCTAssertTrue(castle.complete)
        let blocks = WinterPlay.Castle.bricks
        XCTAssertLessThanOrEqual(castle.bounds.width, 86)
        XCTAssertLessThanOrEqual(castle.bounds.height, 49)
        XCTAssertTrue(blocks.contains { $0.rear && $0.box.maxY > 36 })
        XCTAssertTrue(blocks.contains { !$0.rear && $0.box.minX <= -38 && $0.box.minY == 20 })
        XCTAssertTrue(blocks.contains { !$0.rear && $0.box.maxX >= 38 && $0.box.minY == 20 })
        XCTAssertFalse(blocks.contains { !$0.rear && $0.box.contains(CGPoint(x: 0, y: 8)) })

        let frame = CGRect(x: 0, y: 0, width: 220, height: 125)
        let bitmap = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 220, pixelsHigh: 125,
            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
            bytesPerRow: 0, bitsPerPixel: 0))
        let graphics = try XCTUnwrap(NSGraphicsContext(bitmapImageRep: bitmap))
        NSGraphicsContext.saveGraphicsState()
        defer { NSGraphicsContext.restoreGraphicsState() }
        NSGraphicsContext.current = graphics
        let ctx = graphics.cgContext
        ctx.clear(frame)
        ctx.translateBy(x: 110 - castle.x, y: 0)
        WinterPlayDrawing.scenery(play, in: ctx)
        WinterPlayDrawing.foreground(play, in: ctx)
        ctx.flush()
        let leftTower = (0..<125).reduce(0) { count, y in
            count + ((bitmap.colorAt(x: 79, y: y)?.alphaComponent ?? 0) > 0.1 ? 1 : 0)
        }
        let rightTower = (0..<125).reduce(0) { count, y in
            count + ((bitmap.colorAt(x: 143, y: y)?.alphaComponent ?? 0) > 0.1 ? 1 : 0)
        }
        XCTAssertGreaterThan(leftTower, 21)
        XCTAssertGreaterThan(rightTower, 21)
        let leftFlag = (0..<125).contains { y in
            guard let color = bitmap.colorAt(x: 86, y: y) else { return false }
            return color.alphaComponent > 0.8 && color.redComponent > color.greenComponent + 0.25
        }
        let rightFlag = (0..<125).contains { y in
            guard let color = bitmap.colorAt(x: 142, y: y) else { return false }
            return color.alphaComponent > 0.8 && color.greenComponent > color.redComponent + 0.25
        }
        XCTAssertTrue(leftFlag && rightFlag)
        XCTAssertEqual(castle.planted, [.red, .green])

        // Once the blocks settle, their interiors are still solid.
        play.weather(dt: 85, cursor: nil, snow: { _ in 8 })
        XCTAssertEqual(try XCTUnwrap(play.castle).settling, 0.5, accuracy: 0.01)
        ctx.clear(frame.offsetBy(dx: castle.x - 110, dy: 0))
        WinterPlayDrawing.scenery(play, in: ctx)
        WinterPlayDrawing.foreground(play, in: ctx)
        XCTAssertTrue((0..<125).contains { y in
            (bitmap.colorAt(x: 79, y: y)?.alphaComponent ?? 0) > 0.98
        })

        let y = castle.base + 12
        for x in stride(from: castle.x - 100, through: castle.x + 100, by: 4) {
            play.weather(dt: 1/60, cursor: CGPoint(x: x, y: y), snow: { _ in 8 })
        }
        XCTAssertNotNil(play.castle)
        play.weather(dt: 1/60, cursor: CGPoint(x: castle.x - 100, y: y), snow: { _ in 8 })
        XCTAssertNil(play.castle)
        XCTAssertEqual(play.fragments.count, blocks.count * 2)
    }

    func testSleddingCrewHelpsRiderOutOfSnow() {
        var play = WinterPlay()
        var players = actors()
        var digs = 0
        let terrain = WinterPlay.Terrain(treeX: nil) { _, _, _ in digs += 1 }
        var sawRiderBuried = false
        var sawHelperAfterSpill = false
        for _ in 0..<2600 {
            for i in players.indices {
                players[i].shovel = nil
                players[i].splash = nil
            }
            _ = play.play(dt: 1/60, players: &players, width: width, snow: naturalDrift, terrain: terrain)
            if let victim = players.first(where: { $0.splash != nil && $0.y < self.naturalDrift($0.x) - 6 }) {
                sawRiderBuried = true
                sawHelperAfterSpill = sawHelperAfterSpill || players.contains {
                    $0.shovel != nil && abs($0.x - victim.x) < 30
                }
            }
            if sawHelperAfterSpill && digs > 0 { break }
        }
        XCTAssertTrue(sawRiderBuried && sawHelperAfterSpill)
        XCTAssertGreaterThan(digs, 0)
    }

    func testGrabInterruptsRingAndFourFriendsHelp() throws {
        var game = DockGame(width: width)
        let terrain = WinterPlay.Terrain(treeX: tree) { _, _, _ in }
        for _ in 0..<2000 {
            game.advance(dt: 1/60, terrain: terrain) { _ in 7 }
            if game.players.contains(where: { if case .dance = $0.pose { return true }; return false }) { break }
        }
        XCTAssertEqual(game.winter.activity, .circle)
        XCTAssertTrue(game.players.allSatisfy { $0.x > tree + CGFloat(ChristmasTree.extent.z) })
        let id = 4
        let held = game.players[id]
        game.grab(id, at: CGPoint(x: held.x, y: held.y + 16), now: 1)
        XCTAssertNil(game.winter.activity)
        XCTAssertNotNil(game.toss)
        game.drag(to: CGPoint(x: 370, y: 24), now: 1.5)
        game.drop(now: 1.65)
        let bounds = CGRect(x: -160, y: -70, width: 1060, height: 750)
        var helpers = Set<Int>()
        for _ in 0..<380 {
            game.advance(dt: 1/60, bounds: bounds, terrain: terrain, landing: { _, _ in (44, 44) }) { _ in 44 }
            for i in game.players.indices where game.players[i].shovel != nil && game.toss != nil { helpers.insert(i) }
        }
        XCTAssertEqual(helpers, [0, 1, 2, 3])
        XCTAssertNil(game.toss)
    }
}
