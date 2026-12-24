import AppKit
import XCTest
@testable import Snowhush

final class WindowPlayTests: XCTestCase {
    let bounds = CGRect(x: -200, y: -60, width: 1100, height: 760)
    let bare = PlayEdge(id: 21, left: -160, right: 180, y: 380)
    var window: WindowSurface {
        WindowSurface(id: 22, frame: CGRect(x: 180, y: 60, width: 510, height: 130),
                      blockers: [CGRect(x: 380, y: 105, width: 120, height: 200)],
                      cover: [], cornerRadius: 10, cornerExponent: 2, isDock: false, sweeps: false)
    }

    func ready() -> DockGame {
        var game = DockGame(width: 720, count: 3)
        for _ in 0..<160 { game.advance(dt: 1/60) { _ in 0 } }
        let p = game.players[1]
        game.grab(1, at: CGPoint(x: p.x, y: p.y + 16), now: 3)
        return game
    }

    func testThrowOntoBareWindowAndCloseWhilePlaying() throws {
        var game = ready()
        game.drag(to: CGPoint(x: -90, y: 550), now: 4)
        game.drop(now: 4.3)
        var climbed = false, played = false
        for _ in 0..<800 {
            game.advance(dt: 1/60, bounds: bounds, edges: [bare]) { _ in 0 }
            if case .scramble = game.players[0].pose { climbed = true }
            if game.ball != nil && game.edge?.id == bare.id { played = true }
            XCTAssertFalse(game.players.contains { $0.shovel != nil })
        }
        XCTAssertTrue(climbed && played)
        XCTAssertNil(game.toss)
        XCTAssertTrue(game.players.allSatisfy { bare.contains($0.x) && $0.y == bare.y })
        let shifted = PlayEdge(id: bare.id, left: 100, right: 440, y: 345)
        for i in 1...20 {
            let frame = PlayEdge(id: bare.id, left: bare.left + CGFloat(13*i), right: bare.right + CGFloat(13*i),
                                 y: bare.y - CGFloat(i) * 1.75)
            game.advance(dt: 1/60, edges: [frame]) { _ in 0 }
        }
        XCTAssertTrue(game.players.allSatisfy { shifted.contains($0.x) && $0.y == shifted.y })
        for _ in 0..<330 { game.advance(dt: 1/60) { _ in 18 } }
        XCTAssertNil(game.edge)
        XCTAssertTrue(game.players.allSatisfy { (18...702).contains($0.x) && $0.y == 18 })
    }

    func testLostSupportDropsEachRunnerStraightOntoNextWindow() {
        let below = PlayEdge(id: 44, left: -180, right: 235, y: 145)
        let far = PlayEdge(id: bare.id, left: 420, right: 760, y: 380)
        for remaining in [[below], [below, far]] {
            var game = ready()
            game.drag(to: CGPoint(x: -90, y: 550), now: 4)
            game.drop(now: 4.3)
            for _ in 0..<650 {
                game.advance(dt: 1/60, bounds: bounds, edges: [bare, below]) { _ in 0 }
            }
            XCTAssertEqual(game.edge?.id, bare.id)
            let before = game.players
            for _ in 0..<12 {
                game.advance(dt: 1/60, bounds: bounds, edges: remaining) { _ in 0 }
            }
            for i in before.indices {
                XCTAssertEqual(game.players[i].x, before[i].x, accuracy: 0.1)
                XCTAssertEqual(game.players[i].y, bare.y - 36, accuracy: 4)
                XCTAssertNil(game.players[i].climb)
            }
            for _ in 0..<65 {
                game.advance(dt: 1/60, bounds: bounds, edges: remaining) { _ in 0 }
            }
            XCTAssertEqual(game.edge?.id, below.id)
            XCTAssertTrue(game.players.allSatisfy { $0.y == below.y })
        }
    }

    func testOnlyRunnerAboveLowerWindowLandsThere() {
        var game = ready()
        game.drag(to: CGPoint(x: -90, y: 550), now: 4)
        game.drop(now: 4.3)
        for _ in 0..<650 {
            game.advance(dt: 1/60, bounds: bounds, edges: [bare]) { _ in 0 }
        }
        let x = game.players[0].x
        let below = PlayEdge(id: 54, left: x - 76, right: x + 4, y: 160)
        for _ in 0..<45 {
            game.advance(dt: 1/60, bounds: bounds, edges: [below], landing: { _, _ in (24, 24) }) { _ in 24 }
        }
        XCTAssertEqual(game.players[0].y, 160)
        XCTAssertEqual(game.players[1].y, 24)
        XCTAssertEqual(game.players[2].y, 24)
        for _ in 0..<350 {
            game.advance(dt: 1/60, bounds: bounds, edges: [below]) { _ in 24 }
        }
        XCTAssertTrue(game.players.allSatisfy { $0.y == 160 && below.contains($0.x) })
    }

    func testChooseDepthAndDigFromBottom() {
        var game = ready()
        for y in [195, 91, 0] {
            game.drag(to: CGPoint(x: 350, y: y + 16), now: 5)
            game.advance(dt: 1/60, bounds: bounds, landing: { _, _ in (260, 260) }) { _ in 260 }
            XCTAssertEqual(game.toss?.depth, CGFloat(260 - y))
            XCTAssertEqual(game.players[1].y, CGFloat(y))
        }
        game.drop(now: 5.2)
        game.advance(dt: 1/60, bounds: bounds, landing: { _, _ in (260, 260) }) { _ in 260 }
        XCTAssertEqual(game.players[1].y, 0, accuracy: 0.1)
        var helped = false
        for frame in 1...720 {
            let last = game.players[1].y
            game.advance(dt: 1/60, bounds: bounds, landing: { _, _ in (260, 260) }) { _ in 260 }
            if game.players[1].y < 230 && game.players.contains(where: { $0.shovel != nil }) { helped = true }
            if game.toss?.stage == .digging {
                XCTAssertGreaterThanOrEqual(game.players[1].y, last)
                XCTAssertLessThan(game.players[1].y - last, 2)
            }
            if frame == 120 {
                XCTAssertGreaterThan(game.players[1].y, 0)
                XCTAssertLessThan(game.players[1].y, 200)
            }
        }
        XCTAssertTrue(helped)
        XCTAssertNil(game.toss)
        XCTAssertEqual(game.players[1].y, 260)
    }

    func testDipIntoWindowDriftAndDigTogether() throws {
        let sim = SnowSimulation(width: 1000, height: 900, intensity: 0)
        sim.updateWindows([window], interval: 0.1)
        let edges = PlayEdge.exposed(window, width: 1000).map { sim.localEdge($0, origin: .zero) }
        XCTAssertEqual(edges.count, 2)
        XCTAssertFalse(edges.contains { $0.contains(430) })
        let layer = try XCTUnwrap(edges.first?.snow)
        layer.replace(heights: Array(repeating: 40, count: layer.count))
        layer.refreshTop()
        var game = ready()
        game.drag(to: CGPoint(x: 275, y: 222), now: 4)
        game.advance(dt: 1/60, bounds: bounds, edges: edges) { _ in 0 }
        XCTAssertEqual(game.toss?.stage, .held)
        XCTAssertEqual(game.toss?.depth, 24)
        game.drop(now: 4.01)
        var helpers = Set<Int>()
        var buried = false
        for _ in 0..<700 {
            game.advance(dt: 1/60, bounds: bounds, edges: edges, dig: { p, id in
                XCTAssertEqual(id, self.window.id)
                sim.dig(at: p, window: id)
            }) { _ in 0 }
            if game.toss?.stage == .digging && game.players[1].y < 210 { buried = true }
            for i in game.players.indices where game.players[i].shovel != nil {
                helpers.insert(i)
                XCTAssertLessThan(abs(game.players[i].x - 275), 28)
                XCTAssertGreaterThan(game.players[i].y, 190)
            }
        }
        XCTAssertTrue(buried)
        XCTAssertEqual(helpers, [0, 2])
        XCTAssertNil(game.toss)
        XCTAssertLessThan(layer.heights[layer.clampedIndex(at: 275)], 40)
        XCTAssertFalse(sim.shoveling)
        XCTAssertTrue(game.players.allSatisfy { edges[0].contains($0.x) && $0.y == edges[0].height($0.x) })
    }

    func testRescueBesideDockAndReturnTogether() {
        var game = ready()
        game.drag(to: CGPoint(x: -125, y: -30), now: 4)
        game.drop(now: 4.01)
        var helpers = Set<Int>()
        for _ in 0..<620 {
            game.advance(dt: 1/60, bounds: bounds, landing: { x, _ in
                x < 0 ? (-20, 40) : (0, 0)
            }) { _ in 0 }
            for i in game.players.indices where game.players[i].shovel != nil {
                helpers.insert(i)
                XCTAssertLessThan(abs(game.players[i].x + 125), 28)
                XCTAssertEqual(game.players[i].y, -20)
            }
        }
        XCTAssertEqual(helpers, [0, 2])
        XCTAssertNil(game.toss)
        XCTAssertTrue(game.players.allSatisfy { $0.x >= 18 && $0.x <= 702 && $0.y == 0 })
    }

    func testDipThenPullBackOutAndCloseWindowDuringRescue() throws {
        let sim = SnowSimulation(width: 1000, height: 900, intensity: 0)
        sim.updateWindows([window], interval: 0.1)
        let edges = PlayEdge.exposed(window, width: 1000).map { sim.localEdge($0, origin: .zero) }
        let layer = try XCTUnwrap(edges.first?.snow)
        layer.replace(heights: Array(repeating: 8, count: layer.count))
        var game = ready()
        for (index, y) in [202, 260, 202].enumerated() {
            game.drag(to: CGPoint(x: 260, y: y), now: Double(index + 4))
            game.advance(dt: 1/60, bounds: bounds, edges: edges) { _ in 0 }
            XCTAssertEqual(game.toss?.depth, y == 260 ? 0 : 8)
        }
        game.drop(now: 6.01)
        game.advance(dt: 1/60, bounds: bounds, edges: edges) { _ in 0 }
        XCTAssertEqual(game.toss?.stage, .digging)
        XCTAssertEqual(game.edge?.id, window.id)
        for _ in 0..<510 { game.advance(dt: 1/60, bounds: bounds) { _ in 0 } }
        XCTAssertNil(game.toss)
        XCTAssertNil(game.edge)
        XCTAssertTrue(game.players.allSatisfy { $0.y == 0 && $0.climb == nil })
    }

    @MainActor
    func testMouseDragAndDrawingOnWindowAboveDock() throws {
        _ = NSApplication.shared
        let host = NSWindow(contentRect: CGRect(x: -6000, y: -6000, width: 1000, height: 900),
                            styleMask: .borderless, backing: .buffered, defer: false)
        host.isReleasedWhenClosed = false
        let view = DockGameView()
        host.contentView?.addSubview(view)
        defer { view.close(); host.close() }
        let sim = SnowSimulation(width: 1000, height: 900, intensity: 0)
        sim.updateWindows([window], interval: 0.1)
        let shelf = CGRect(x: 125, y: 6, width: 670, height: 58)
        let layer = try XCTUnwrap(sim.localEdge(PlayEdge(id: window.id, left: 180, right: 380, y: 190),
                                                origin: .zero).snow)
        layer.replace(heights: Array(repeating: 40, count: layer.count))
        layer.refreshTop()
        view.edges = PlayEdge.exposed(window, width: 1000)
        let now = CACurrentMediaTime()
        func tick(_ frame: Int) {
            view.advance(shelf: shelf, simulation: sim, now: now + Double(frame) / 60)
        }
        for i in 0...190 { tick(i) }
        let handle = try XCTUnwrap(NSApp.windows.compactMap { $0 as? PlayerHandle }.first {
            $0.owner === view && $0.index == 1
        })
        func mouse(_ type: NSEvent.EventType, _ at: CGPoint, _ t: Double) throws {
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: at, modifierFlags: [],
                timestamp: t, windowNumber: handle.windowNumber, context: nil, eventNumber: 1,
                clickCount: 1, pressure: 1))
            handle.sendEvent(event)
        }
        try mouse(.leftMouseDown, CGPoint(x: 11, y: 16), 1)
        let at = handle.convertPoint(fromScreen: host.convertPoint(toScreen: CGPoint(x: 260, y: 222)))
        try mouse(.leftMouseDragged, at, 1.5)
        tick(191)
        XCTAssertTrue(sim.holdingPlayer)
        XCTAssertGreaterThan(try XCTUnwrap(view.game?.toss?.depth), 20)
        try mouse(.leftMouseUp, at, 1.6)
        XCTAssertFalse(sim.holdingPlayer)
        var drewRescue = false
        for i in 192...860 {
            tick(i)
            if !drewRescue, let game = view.game, game.players.filter({ $0.shovel != nil }).count == 4 {
                let pixels = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
                view.cacheDisplay(in: view.bounds, to: pixels)
                drewRescue = pixels.pixelsWide > 0
            }
        }
        XCTAssertTrue(drewRescue)
        XCTAssertTrue(handle.isVisible)
        XCTAssertEqual(view.game?.edge?.id, window.id)
        let feet = host.convertPoint(fromScreen: handle.frame.origin)
        XCTAssertTrue((190...231).contains(feet.y))
        XCTAssertTrue(view.frame.contains(feet))
    }

    func testBuildLadderAndJumpBackIntoDeepSnow() {
        var runner = DockGame.Runner(x: 130, y: 120, face: 1)
        let dock = PlayEdge(id: 0, left: 0, right: 720, y: 0)
        runner.climb = .init(runner, edge: bare, index: 0)
        var rungs = Set<Int>()
        for _ in 0..<240 where runner.climb != nil {
            runner.travel(to: bare, dt: 1/60, deep: 100) { _ in self.bare.y }
            if let ladder = runner.climb?.ladder {
                XCTAssertTrue(bare.contains(ladder.x))
                XCTAssertEqual(ladder.bottom, 120)
                XCTAssertGreaterThanOrEqual(ladder.top + 10, runner.y)
                rungs.insert(Int(ladder.top / 10))
            }
        }
        XCTAssertGreaterThan(rungs.count, 15)
        XCTAssertNil(runner.climb)
        XCTAssertEqual(runner.y, bare.y, accuracy: 0.1)
        runner.climb = .init(runner, edge: dock, index: 0)
        var high = runner.y, low = runner.y
        for _ in 0..<240 where runner.climb != nil {
            runner.travel(to: dock, dt: 1/60, deep: 100) { _ in 120 }
            XCTAssertNil(runner.climb?.ladder)
            if case .scramble = runner.pose { XCTAssertNotNil(runner.splash) }
            high = max(high, runner.y)
            low = min(low, runner.y)
        }
        XCTAssertGreaterThan(high, bare.y + 10)
        XCTAssertLessThan(low, 105)
        XCTAssertNil(runner.climb)
        XCTAssertEqual(runner.y, 120)
    }

    func testDropFromDisappearingWindowSplashesOnlyInDeepSnow() {
        for depth: CGFloat in [45, 122] {
            var game = ready()
            game.drag(to: CGPoint(x: -90, y: 550), now: 4)
            game.drop(now: 4.3)
            for _ in 0..<650 {
                game.advance(dt: 1/60, bounds: bounds, edges: [bare]) { _ in 0 }
            }
            var splashed = false
            for _ in 0..<120 {
                game.advance(dt: 1/60, bounds: bounds, landing: { _, _ in (depth, depth) }) { _ in depth }
                if game.players.contains(where: { $0.splash != nil && $0.y < depth - 10 }) { splashed = true }
            }
            XCTAssertEqual(splashed, depth == 122)
        }
    }

    func testPlayersExploreWithoutMouse() {
        var game = DockGame(width: 720, count: 3)
        let second = PlayEdge(id: 55, left: 200, right: 810, y: 190)
        var visited = Set<CGWindowID>()
        for _ in 0..<3600 {
            game.advance(dt: 1/60, bounds: bounds, edges: [bare, second]) { _ in 0 }
            if let edge = game.edge, game.players.allSatisfy({ edge.contains($0.x) && $0.y == edge.y }) {
                visited.insert(edge.id)
            }
        }
        XCTAssertEqual(visited, [bare.id, second.id])
    }
}
