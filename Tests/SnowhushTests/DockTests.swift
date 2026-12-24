import XCTest
import AppKit
import Metal
@testable import Snowhush

final class DockTests: XCTestCase {
    let shelf = WindowSurface(id: 100, frame: CGRect(x: 50, y: 6, width: 400, height: 54),
                              blockers: [], cover: [], cornerRadius: 22, cornerExponent: 2.5,
                              isDock: true, sweeps: false)

    func testTreeStaysOnDockEvenAtMidnight() throws {
        let sim = SnowSimulation(width: 500, height: 320, intensity: 0.1)
        sim.windowFrames = [SIMD4(0, 0, 500, 320)]
        sim.updateWindows([shelf], interval: 0.2)
        sim.newYear = true
        sim.placeTree(on: shelf.frame)
        sim.celebration = 0
        sim.advanceHidden(seconds: 1)
        sim.advanceHidden(seconds: 1)
        let tree = try XCTUnwrap(sim.tree)
        XCTAssertEqual(tree.base.x, sim.treeStand.x)
        XCTAssertEqual(tree.base.y, Float(shelf.frame.maxY), accuracy: 0.1)
        XCTAssertTrue(tree.presents.allSatisfy { $0.bottom >= tree.base.y - 0.2 })
        sim.placeTree(on: CGRect(x: 150, y: 6, width: 300, height: 100))
        XCTAssertEqual(tree.base.y, 106, accuracy: 0.1)
        XCTAssertGreaterThan(tree.base.x, 215)
        sim.placeTree(on: nil)
        XCTAssertEqual(tree.base.y, 0, accuracy: 0.1)
        sim.newYear = false
        XCTAssertNil(sim.tree)
    }

    func testHiddenAccumulation() throws {
        let sim = SnowSimulation(width: 500, height: 265, intensity: 1)
        sim.thaws = true
        sim.updateWindows([shelf], interval: 0.2)
        XCTAssertEqual(sim.pileTop, 0)
        for _ in 0..<150 { sim.advanceHidden(seconds: 0.2) }
        XCTAssertGreaterThan(sim.pileTop, 0)
        XCTAssertGreaterThan(try XCTUnwrap(sim.dockSnow).top, 0)
    }

    func testShovelClearsOnlySweptColumns() throws {
        let sim = SnowSimulation(width: 500, height: 320, intensity: 0)
        sim.updateWindows([shelf], interval: 0.2)
        let layer = try XCTUnwrap(sim.dockSnow)
        layer.replace(heights: Array(repeating: 12, count: layer.count))
        layer.refreshTop()
        // Ordinary mouse motion must leave a drift intact, even directly over the Dock.
        for x in stride(from: Float(140), through: 260, by: 3) {
            _ = sim.step(dt: 1/60, cursor: SIMD2(x, 72))
        }
        XCTAssertGreaterThan(layer.heights[layer.clampedIndex(at: 210)], 10)
        sim.shoveling = true
        for _ in 0..<3 { _ = sim.step(dt: 1/60, cursor: SIMD2(140, 64)) }
        XCTAssertGreaterThan(layer.heights[layer.clampedIndex(at: 140)], 10)
        for x: Float in [140, 180, 260] {
            _ = sim.step(dt: 1/60, cursor: SIMD2(x, 64))
        }
        XCTAssertLessThan(layer.heights[layer.clampedIndex(at: 210)], 0.1)
        XCTAssertGreaterThan(layer.heights[layer.clampedIndex(at: 350)], 10)
        sim.shoveling = false
        for x in stride(from: Float(320), through: 390, by: 3) {
            _ = sim.step(dt: 1/60, cursor: SIMD2(x, 72))
        }
        XCTAssertGreaterThan(layer.heights[layer.clampedIndex(at: 350)], 10)
    }

    func testArrivalAndRalliesStayOnDock() {
        for width: CGFloat in [80, 320, 900, 1700] {
            var game = DockGame(width: width)
            XCTAssertEqual(game.players.count, 5)
            XCTAssertTrue(game.players.allSatisfy { $0.y < -34 })
            var throwers = Set<Int>()
            var peaked = false
            for _ in 0..<2100 {
                game.advance(dt: 1/30) { _ in 0 }
                for p in game.players {
                    XCTAssertTrue((17...width-17).contains(p.x))
                    if game.phase == .arrive && p.y > 0 { peaked = true }
                    if game.phase != .arrive { XCTAssertEqual(p.y, 0) }
                }
                if let b = game.ball {
                    throwers.insert(game.turn)
                    XCTAssertTrue((0...width).contains(b.x))
                    XCTAssertTrue((0...150).contains(b.y))
                }
            }
            XCTAssertTrue(peaked)
            XCTAssertEqual(throwers, [0, 1, 2, 3, 4])
        }
    }

    func testSwipeKnocksPlayerDownAndTheyThrowBack() throws {
        for index in 0..<3 {
            var game = DockGame(width: 720, count: 3)
            for _ in 0..<68 { game.advance(dt: 1/30) { _ in 0 } }
            let x = game.players[index].x
            let start = CGPoint(x: x - 38, y: 17)
            let end = CGPoint(x: x + 38, y: 17)
            game.advance(dt: 1/30, cursor: start) { _ in 0 }
            game.advance(dt: 1/30, cursor: end) { _ in 0 }
            XCTAssertEqual(game.turn, index)
            XCTAssertEqual(game.phase, .knocked)
            let aim = CGPoint(x: 350, y: 70)
            for _ in 0..<10 { game.advance(dt: 1/30, cursor: aim) { _ in 0 } }
            XCTAssertEqual(game.players[index].tilt, 1)
            for _ in 0..<90 {
                game.advance(dt: 1/30, cursor: aim) { _ in 0 }
                if game.ball != nil { break }
            }
            XCTAssertEqual(game.turn, index)
            XCTAssertEqual(try XCTUnwrap(game.shot).end, aim)
            XCTAssertEqual(game.players[index].tilt, 0)
            for _ in 0..<48 { game.advance(dt: 1/30) { _ in 0 } }
            XCTAssertNil(game.reply)
        }
    }

    func testStillCursorGetsWaveAndSlowCursorDoesNotKnockDown() {
        var game = DockGame(width: 800, count: 3)
        for _ in 0..<70 { game.advance(dt: 1/30, cursor: CGPoint(x: 400, y: 40)) { _ in 0 } }
        XCTAssertEqual(game.phase, .wave)
        XCTAssertTrue([PlayPose.wave(0), .wave(1)].contains(game.players[1].pose))
        for x in 380...420 {
            game.advance(dt: 1/60, cursor: CGPoint(x: x, y: 18)) { _ in 0 }
            XCTAssertNotEqual(game.phase, .knocked)
        }
        game.advance(dt: 1/60, cursor: nil) { _ in 0 }
        game.advance(dt: 1/60, cursor: CGPoint(x: 40, y: 18)) { _ in 0 }
        XCTAssertNil(game.reply)
    }

    func testResizingKeepsTheRally() {
        var game = DockGame(width: 1500)
        for _ in 0..<900 {
            game.advance(dt: 1/30) { _ in 15 }
            if game.ball != nil { break }
        }
        XCTAssertNotNil(game.ball)
        for width: CGFloat in [400, 90, 1420] {
            game.resize(to: width)
            XCTAssertTrue(game.players.allSatisfy { (17...width-17).contains($0.x) })
            XCTAssertTrue((0...width).contains(game.ball?.x ?? -1))
        }
    }

    func testStaleDockCoordinatesAfterModeChange() throws {
        let stale = CGRect(x: 53, y: 1022, width: 1603, height: 90)
        let bounds = CGRect(x: 0, y: 0, width: 2560, height: 1440)
        let result = try XCTUnwrap(WindowTracker.bottomRoom(stale, on: bounds, singleDisplayInset: 90))
        XCTAssertEqual(result.maxY, bounds.maxY)
        XCTAssertEqual(result.midX, bounds.midX)
        XCTAssertNil(WindowTracker.bottomRoom(stale, on: bounds, singleDisplayInset: nil))
        XCTAssertNil(WindowTracker.bottomRoom(stale, on: bounds, singleDisplayInset: 0))
    }

    func testSnowCanGrowPastOriginalLimitAndSupportsFeet() throws {
        let sim = SnowSimulation(width: 500, height: 320, intensity: 1)
        sim.updateWindows([shelf], interval: 0.2)
        sim.thaws = false
        let layer = try XCTUnwrap(sim.dockSnow)
        layer.replace(heights: Array(repeating: 22, count: layer.count))
        layer.refreshTop()
        let before = layer.heights.reduce(0, +)
        for _ in 0..<45 { sim.advanceHidden(seconds: 1) }
        XCTAssertGreaterThan(layer.heights.reduce(0, +), before)
        XCTAssertGreaterThan(sim.spriteCount, 0)
        let i = layer.clampedIndex(at: 210)
        let top = CGFloat(layer.surface(i))
        XCTAssertEqual(sim.walkingHeight(at: 210, shelf: 60), top, accuracy: 0.1)
        let hit = sim.landing(at: 210, below: 300)
        XCTAssertEqual(hit.surface, top, accuracy: 0.1)
        XCTAssertGreaterThan(hit.depth, 15)
    }

    func testLiftInterruptsShotAndFriendsRespondUntilRecovery() throws {
        var game = DockGame(width: 760, count: 3)
        for _ in 0..<900 {
            game.advance(dt: 1/60) { _ in 30 }
            if game.ball != nil { break }
        }
        XCTAssertNotNil(game.ball)
        let id = (game.turn + 1) % 3
        let p = game.players[id]
        game.grab(id, at: CGPoint(x: p.x, y: p.y + 16), now: 1)
        game.drag(to: CGPoint(x: 350, y: 430), now: 1.4)
        let bounds = CGRect(x: -100, y: -70, width: 900, height: 720)
        for _ in 0..<180 { game.advance(dt: 1/60, bounds: bounds) { _ in 30 } }
        XCTAssertEqual(game.players[id].y, 414, accuracy: 0.1)
        XCTAssertNil(game.ball)
        for i in game.players.indices where i != id {
            XCTAssertLessThan(abs(game.players[i].x - 350), 70)
            XCTAssertTrue([PlayPose.wave(0), .wave(1)].contains(game.players[i].pose))
        }
        game.drop(now: 5)
        var headFirst = false, rescued = false
        for _ in 0..<230 {
            game.advance(dt: 1/60, bounds: bounds, landing: { _, _ in (30, 30) }) { _ in 30 }
            if game.toss?.stage == .digging, game.players[id].y < 15 {
                headFirst = headFirst || abs(game.players[id].tilt) > 1.8
                rescued = rescued || game.players.indices.contains { $0 != id && game.players[$0].pose == .scoop }
            }
        }
        XCTAssertTrue(headFirst && rescued)
        XCTAssertNil(game.toss)
        XCTAssertEqual(game.players[id].y, 30)
        XCTAssertNotEqual(game.phase, .arrive)
    }

    func testThrowOffDockReturnsToShelf() {
        var toss = PlayerToss(id: 1, feet: .zero, mouse: .zero, now: 0)
        toss.move(to: CGPoint(x: -80, y: 100), at: 0.15)
        toss.release(at: 0.16)
        XCTAssertLessThan(toss.velocity.x, 0)
        var impact = false, finished = false
        for _ in 0..<250 {
            finished = toss.step(dt: 1/60, bounds: CGRect(x: -300, y: -80, width: 900, height: 550),
                                 width: 500, landing: { _, _ in (-50, 6) }) { _ in 19 }
            if toss.stage == .digging {
                impact = true
                XCTAssertGreaterThanOrEqual(toss.position.y, -56)
                XCTAssertLessThan(toss.position.x, 0)
            }
            if finished { break }
        }
        XCTAssertTrue(impact && finished)
        XCTAssertEqual(toss.position.y, 19, accuracy: 0.1)
        XCTAssertEqual(toss.position.x, 18)
    }

    func testRunnersVisitTreeAndFollowSnow() {
        var game = DockGame(width: 780)
        game.visitsTree = true
        var tapped = false
        for _ in 0..<600 {
            game.advance(dt: 1/60) { x in 20 + x / 50 }
            if game.phase != .arrive {
                for player in game.players {
                    XCTAssertEqual(player.y, 20 + player.x / 50, accuracy: 0.01)
                }
            }
            if game.nudgedTree {
                XCTAssertEqual(game.players[0].x, 18, accuracy: 1)
                tapped = true
            }
        }
        XCTAssertTrue(tapped)
    }

    func testBrushingTreeWithoutShovelDoesNotDigSnow() throws {
        let sim = SnowSimulation(width: 500, height: 480, intensity: 0)
        sim.updateWindows([shelf], interval: 0.2)
        sim.newYear = true
        sim.placeTree(on: shelf.frame)
        sim.advanceHidden(seconds: 1)
        sim.advanceHidden(seconds: 1)
        let tree = try XCTUnwrap(sim.tree)
        let drift = try XCTUnwrap(sim.dockSnow)
        drift.replace(heights: Array(repeating: 14, count: drift.count))
        drift.refreshTop()
        var touched = false
        for y: Float in [72, 110, 150, 195] {
            for dx in stride(from: Float(-85), through: 85, by: 4) {
                _ = sim.step(dt: 1/60, cursor: SIMD2(tree.base.x + dx, y))
                touched = touched || tree.touched
            }
        }
        XCTAssertFalse(sim.shoveling)
        XCTAssertTrue(touched)
        XCTAssertGreaterThan(drift.heights[drift.clampedIndex(at: tree.base.x)], 12)
    }

    func testTreeAndGiftsStayFixedInFrontOfDeepSnow() throws {
        let sim = SnowSimulation(width: 500, height: 900, intensity: 0)
        sim.updateWindows([shelf], interval: 0.2)
        sim.newYear = true
        sim.placeTree(on: shelf.frame)
        let drift = try XCTUnwrap(sim.dockSnow)
        drift.replace(heights: Array(repeating: 245, count: drift.count))
        drift.refreshTop()
        for _ in 0..<4 { sim.advanceHidden(seconds: 1) }
        let tree = try XCTUnwrap(sim.tree)
        let top = drift.surface(drift.clampedIndex(at: tree.base.x))
        XCTAssertGreaterThan(top, 230)
        XCTAssertEqual(tree.base.y, sim.treeStand.y, accuracy: 0.1)
        XCTAssertTrue(tree.presents.allSatisfy { $0.bottom == tree.base.y })
        sim.placeTree(on: CGRect(x: 70, y: 0, width: 360, height: 85))
        XCTAssertTrue(tree.presents.allSatisfy { $0.bottom == tree.base.y })
    }

    func testFastSwipeScattersSnowWithoutSwitchingOnShovel() throws {
        let sim = SnowSimulation(width: 500, height: 480, intensity: 0)
        sim.updateWindows([shelf], interval: 0.2)
        sim.thaws = false
        let layer = try XCTUnwrap(sim.dockSnow)
        layer.replace(heights: Array(repeating: 40, count: layer.count))
        layer.refreshTop()
        for x: Float in [130, 195, 260] {
            _ = sim.step(dt: 1/60, cursor: SIMD2(x, 104))
        }
        let height = layer.heights[layer.clampedIndex(at: 160)]
        XCTAssertLessThan(height, 39)
        XCTAssertGreaterThan(height, 15)
        XCTAssertFalse(sim.shoveling)
    }

    func testCoverageCountsOverlappingGroundAndDockOnce() {
        func layer(y: Float, depth: Float) -> SnowLayer {
            let layer = SnowLayer(origin: SIMD2(0, y), columns: 100, columnWidth: 2,
                                  depth: 40, opensAtEdges: false, phases: (0, 0))
            layer.replace(heights: Array(repeating: depth, count: layer.count))
            layer.refreshTop()
            return layer
        }
        let ground = layer(y: 0, depth: 75)
        let dock = layer(y: 40, depth: 60)
        let area: Float = 200 * 200
        func fraction() -> Float { (ground.snowArea() + dock.snowArea(over: ground)) / area }
        XCTAssertEqual(fraction(), 0.5, accuracy: 0.0001)
        XCTAssertTrue(ground.meltExcess(dt: 0.2, area: area, shelf: dock))
        XCTAssertTrue((0.49..<0.5).contains(fraction()))
        for _ in 0..<300 { _ = ground.meltExcess(dt: 1/24, area: area, shelf: dock) }
        XCTAssertEqual(fraction(), 0.4, accuracy: 0.001)
        XCTAssertFalse(ground.meltExcess(dt: 1/24, area: area, shelf: dock))
        dock.replace(heights: Array(repeating: 55, count: dock.count))
        dock.refreshTop()
        XCTAssertGreaterThan(fraction(), 0.4)
        XCTAssertFalse(ground.meltExcess(dt: 1/24, area: area, shelf: dock))
        XCTAssertTrue(ground.meltExcess(dt: 0.1, area: area * 0.5, shelf: dock))
        XCTAssertGreaterThan(fraction(), 0.46)
    }

    func testSnowAccumulatesOnHighWindowsAndFallsAfterClosing() throws {
        let sim = SnowSimulation(width: 500, height: 480, intensity: 1)
        let high = WindowSurface(id: 244, frame: CGRect(x: 125, y: 180, width: 250, height: 120),
                                 blockers: [], cover: [], cornerRadius: 0, cornerExponent: 2,
                                 isDock: false, sweeps: false)
        sim.updateWindows([shelf, high], interval: 0.2)
        for _ in 0..<18 { sim.advanceHidden(seconds: 1) }
        let edge = sim.localEdge(try XCTUnwrap(PlayEdge.exposed(high, width: 500).first), origin: .zero)
        let layer = try XCTUnwrap(edge.snow)
        XCTAssertGreaterThan(layer.top, 0)
        XCTAssertGreaterThan(sim.pileTop, 0)
        XCTAssertGreaterThan(try XCTUnwrap(sim.dockSnow).top, 0)
        XCTAssertGreaterThan(edge.height(240), 300)
        sim.intensity = 0
        let count = sim.spriteCount
        sim.updateWindows([shelf], interval: 0.1)
        XCTAssertGreaterThan(sim.spriteCount, count)
        XCTAssertEqual(layer.heights.max(), 0)
    }

    func testWindowMeltsOnItsOwnCycleAndKeepsReceivingSnow() throws {
        let sim = SnowSimulation(width: 840, height: 600, intensity: 0)
        let high = WindowSurface(id: 244, frame: CGRect(x: 10, y: 310, width: 820, height: 80),
                                 blockers: [], cover: [], cornerRadius: 0, cornerExponent: 2,
                                 isDock: false, sweeps: false)
        sim.updateWindows([high], interval: 0.2)
        let edge = sim.localEdge(try XCTUnwrap(PlayEdge.exposed(high, width: 840).first), origin: .zero)
        let layer = try XCTUnwrap(edge.snow)
        layer.replace(heights: Array(repeating: 44, count: layer.count))
        layer.refreshTop()
        sim.advanceHidden(seconds: 0.2)
        XCTAssertGreaterThan(layer.top, 42)
        XCTAssertLessThan(layer.top, 44)
        for _ in 0..<18 { sim.advanceHidden(seconds: 1) }
        let after = layer.snowArea() / layer.width
        XCTAssertEqual(after, 32, accuracy: 1)
        sim.intensity = 1
        for _ in 0..<5 { sim.advanceHidden(seconds: 1) }
        XCTAssertGreaterThan(layer.snowArea() / layer.width, after)
    }

    func testTreeShaderCompiles() throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        _ = try TreeRenderer(device: device, queue: XCTUnwrap(device.makeCommandQueue()), pixelFormat: .bgra8Unorm)
    }
}
