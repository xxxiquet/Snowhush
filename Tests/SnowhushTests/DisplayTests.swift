import AppKit
import Metal
import XCTest
@testable import Snowhush

final class DisplayTests: XCTestCase {
    @MainActor
    func testMenuKeepsLoginWithoutSponsorship() throws {
        _ = NSApplication.shared
        let delegate = AppDelegate()
        let status = delegate.makeStatusItem()
        defer { NSStatusBar.system.removeStatusItem(status) }
        let menu = try XCTUnwrap(status.menu)
        delegate.menuNeedsUpdate(menu)
        let settings = try XCTUnwrap(menu.item(withTitle: tr("settings"))?.submenu)
        XCTAssertTrue(settings.item(withTitle: tr("login"))?.view is MenuToggle)
        for group in [menu, settings] {
            XCTAssertNil(group.item(withTitle: tr("support")))
        }
    }

    @MainActor
    func testShovelSetting() throws {
        _ = NSApplication.shared
        let saved = UserDefaults.standard.object(forKey: "shoveling")
        defer { UserDefaults.standard.set(saved, forKey: "shoveling") }
        UserDefaults.standard.set(true, forKey: "shoveling") // Legacy installations saved this between launches.
        let delegate = AppDelegate()
        let status = delegate.makeStatusItem()
        defer { NSStatusBar.system.removeStatusItem(status) }
        let menu = try XCTUnwrap(status.menu)
        delegate.menuNeedsUpdate(menu)
        XCTAssertNil(menu.item(withTitle: tr("shovel")))
        let settings = try XCTUnwrap(menu.item(withTitle: tr("settings"))?.submenu)
        let item = try XCTUnwrap(settings.item(withTitle: tr("shovel")))
        let check = try XCTUnwrap(item.view as? MenuToggle)
        XCTAssertEqual(item.state, .off)
        XCTAssertTrue(check.accessibilityPerformPress())
        XCTAssertEqual(item.state, .on)
        delegate.menuNeedsUpdate(menu)
        XCTAssertEqual(item.state, .on)
        let next = AppDelegate()
        let reopened = next.makeStatusItem()
        defer { NSStatusBar.system.removeStatusItem(reopened) }
        let second = try XCTUnwrap(reopened.menu)
        next.menuNeedsUpdate(second)
        XCTAssertEqual(second.item(withTitle: tr("settings"))?.submenu?.item(withTitle: tr("shovel"))?.state, .off)
        XCTAssertTrue(check.accessibilityPerformPress())
        XCTAssertEqual(item.state, .off)
        delegate.menuNeedsUpdate(menu)
        XCTAssertEqual(item.state, .off)
    }

    @MainActor
    func testWeatherCanBeDisabledAndSnowSwitchesKeepTheirValues() throws {
        _ = NSApplication.shared
        let defaults = UserDefaults.standard
        let keys = ["weatherEnabled", "dockTree", "dockPlayers", "mode", "mixed"]
        let saved = keys.map { ($0, defaults.object(forKey: $0)) }
        defer {
            for (key, value) in saved {
                if let value { defaults.set(value, forKey: key) } else { defaults.removeObject(forKey: key) }
            }
        }
        Preferences.weatherEnabled = true
        Preferences.dockTree = true
        Preferences.dockPlayers = true
        Preferences.mode = .snow
        Preferences.mixed = false
        let delegate = AppDelegate()
        let status = delegate.makeStatusItem()
        defer { NSStatusBar.system.removeStatusItem(status) }
        let statusIcon = try XCTUnwrap(status.button?.image)
        XCTAssertTrue(status.isVisible)
        XCTAssertEqual(status.autosaveName, "Snowhush")
        let menu = try XCTUnwrap(status.menu)
        let settings = try XCTUnwrap(menu.item(withTitle: tr("settings"))?.submenu)
        let modes = try XCTUnwrap(menu.item(withTitle: tr("mode"))?.submenu)
        let tree = try XCTUnwrap(settings.item(withTitle: tr("dock.tree")))
        let people = try XCTUnwrap(settings.item(withTitle: tr("dock.players")))
        let noWeather = try XCTUnwrap(modes.item(withTitle: tr("weather.off")))
        func press(_ item: NSMenuItem) throws {
            XCTAssertTrue(try XCTUnwrap(item.view as? MenuToggle).accessibilityPerformPress())
            delegate.menuNeedsUpdate(menu)
        }
        delegate.menuNeedsUpdate(menu)
        XCTAssertEqual(tree.state, .on)
        XCTAssertEqual(people.state, .on)
        try press(tree)
        XCTAssertEqual(tree.state, .off)
        XCTAssertEqual(people.state, .on)
        try press(noWeather)
        XCTAssertTrue(Preferences.modes.isEmpty)
        XCTAssertEqual(noWeather.state, .on)
        XCTAssertFalse(tree.isEnabled)
        XCTAssertFalse(people.isEnabled)
        XCTAssertTrue(status.button?.image === statusIcon)
        try press(XCTUnwrap(modes.item(withTitle: tr("rain"))))
        XCTAssertEqual(Preferences.modes, [.rain])
        XCTAssertFalse(people.isEnabled)
        try press(XCTUnwrap(modes.item(withTitle: tr("snow"))))
        XCTAssertEqual(Preferences.modes, [.snow])
        XCTAssertTrue(tree.isEnabled && people.isEnabled)
        XCTAssertEqual(tree.state, .off)
        XCTAssertEqual(people.state, .on)
    }

    @MainActor
    func testFigureAndTreeVisibilityUseSelectedModeBeforeTheGustEnds() throws {
        _ = NSApplication.shared
        let displays = Displays()
        displays.update(screens: NSScreen.screens)
        let screen = try XCTUnwrap(NSScreen.screens.first { $0.displayID == WindowTracker.dockDisplay() })
        let overlay = try XCTUnwrap(ScreenSnow(screen: screen, device: XCTUnwrap(MTLCreateSystemDefaultDevice()),
                                               displays: displays, surfaces: { [.dock] }))
        defer { overlay.close() }
        overlay.setActive(false, asleep: true)
        overlay.stepAside(true)
        overlay.configureScene(modes: [.snow], tree: false, players: true)
        XCTAssertFalse(overlay.treeEnabled)
        XCTAssertTrue(overlay.playersEnabled)
        XCTAssertNil(overlay.simulation.tree)
        overlay.configureScene(modes: [.snow], tree: true, players: false)
        XCTAssertTrue(overlay.treeEnabled)
        XCTAssertFalse(overlay.playersEnabled)
        XCTAssertNotNil(overlay.simulation.tree)

        for modes: [Mode] in [[.rain], [.autumn], [.blossom], [.snow, .rain], []] {
            overlay.configureScene(modes: modes, tree: true, players: true)
            XCTAssertFalse(overlay.treeEnabled || overlay.playersEnabled)
            XCTAssertNil(overlay.simulation.tree)
        }
        XCTAssertEqual(overlay.simulation.modes, [.snow])
        RunLoop.main.run(until: Date().addingTimeInterval(0.35))
        XCTAssertEqual(overlay.window.alphaValue, 0)
        XCTAssertEqual(overlay.dock.window.alphaValue, 0)
        XCTAssertEqual(overlay.scene.alphaValue, 0)
    }

    @MainActor
    func testBackgroundTimerAndSleep() throws {
        _ = NSApplication.shared
        let current = NSScreen.screens
        let screen = try XCTUnwrap(current.first { $0.displayID == WindowTracker.dockDisplay() })
        let displays = Displays()
        displays.update(screens: current)
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let overlay = try XCTUnwrap(ScreenSnow(screen: screen, device: device, displays: displays, surfaces: { [.dock] }))
        defer { overlay.close() }
        overlay.updateTreeDisplay()
        overlay.simulation.intensity = 0.5
        overlay.setActive(false, asleep: false)
        let tree = try XCTUnwrap(overlay.simulation.tree)
        let before = tree.time
        RunLoop.main.run(until: Date().addingTimeInterval(1.0))
        XCTAssertGreaterThan(tree.time, before + 0.5)
        XCTAssertGreaterThan(overlay.simulation.spriteCount, 0)
        overlay.setActive(false, asleep: true)
        let paused = tree.time
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        XCTAssertEqual(tree.time, paused)
    }

    @MainActor
    func testPlayerHandlesDragAndBackgroundContinuity() throws {
        _ = NSApplication.shared
        let host = NSWindow(contentRect: CGRect(x: -6000, y: -6000, width: 900, height: 650),
                            styleMask: .borderless, backing: .buffered, defer: false)
        host.isReleasedWhenClosed = false
        let view = DockGameView()
        host.contentView?.addSubview(view)
        defer { view.close(); host.close() }
        let sim = SnowSimulation(width: 900, height: 650, intensity: 1)
        let shelf = CGRect(x: 70, y: 6, width: 700, height: 60)
        let start = CACurrentMediaTime()
        for i in 0...180 {
            view.advance(shelf: shelf, simulation: sim, visible: false, now: start + Double(i) / 60)
        }
        let hidden = try XCTUnwrap(view.game)
        XCTAssertNotEqual(hidden.phase, .arrive)
        XCTAssertTrue(view.isHidden)
        view.advance(shelf: shelf, simulation: sim, now: start + 3.04)
        XCTAssertFalse(view.isHidden)
        XCTAssertNotEqual(view.game?.phase, .arrive)
        let handles = NSApp.windows.compactMap { $0 as? PlayerHandle }.filter { $0.owner === view }
        XCTAssertEqual(handles.count, 5)
        let panel = try XCTUnwrap(handles.first)
        XCTAssertFalse(panel.ignoresMouseEvents)
        func mouse(_ type: NSEvent.EventType, _ y: CGFloat, _ time: TimeInterval) throws {
            let event = try XCTUnwrap(NSEvent.mouseEvent(with: type, location: CGPoint(x: 11, y: y),
                modifierFlags: [], timestamp: time, windowNumber: panel.windowNumber, context: nil,
                eventNumber: 1, clickCount: 1, pressure: 1))
            panel.sendEvent(event)
        }
        try mouse(.leftMouseDown, 15, 1)
        try mouse(.leftMouseDragged, 270, 1.1)
        view.advance(shelf: shelf, simulation: sim, now: start + 3.08)
        XCTAssertEqual(view.game?.toss?.stage, .held)
        XCTAssertGreaterThan(try XCTUnwrap(view.game?.toss?.position.y), 250)
        try mouse(.leftMouseUp, 270, 1.5)
        XCTAssertEqual(view.game?.toss?.stage, .flight)
        view.hide()
        XCTAssertTrue(handles.allSatisfy { !$0.isVisible })
        view.advance(shelf: shelf, simulation: sim, visible: false, now: start + 3.4)
        XCTAssertNotEqual(view.game?.phase, .arrive)
        XCTAssertLessThan(try XCTUnwrap(view.game?.toss?.position.y), 245)
    }

    @MainActor
    func testSceneFadesAndSlidesWithoutRecreatingTree() throws {
        _ = NSApplication.shared
        let displays = Displays()
        displays.update(screens: NSScreen.screens)
        let screen = try XCTUnwrap(NSScreen.screens.first { $0.displayID == WindowTracker.dockDisplay() })
        let overlay = try XCTUnwrap(ScreenSnow(screen: screen, device: XCTUnwrap(MTLCreateSystemDefaultDevice()),
                                               displays: displays, surfaces: { [.dock] }))
        defer { overlay.close() }
        overlay.updateTreeDisplay()
        overlay.setActive(false, asleep: true)
        overlay.stepAside(true)
        // Let any queued Metal frame finish before driving the transition ourselves.
        RunLoop.main.run(until: Date().addingTimeInterval(0.12))
        let tree = try XCTUnwrap(overlay.simulation.tree)
        overlay.setScenePresented(true)
        RunLoop.main.run(until: Date().addingTimeInterval(0.35))
        XCTAssertEqual(overlay.scene.alphaValue, 1, accuracy: 0.01)
        let shown = overlay.scene.frame.minY
        overlay.setScenePresented(false)
        RunLoop.main.run(until: Date().addingTimeInterval(0.085))
        XCTAssertGreaterThan(overlay.scene.alphaValue, 0)
        XCTAssertLessThan(overlay.scene.alphaValue, 1)
        XCTAssertLessThan(overlay.scene.frame.minY, shown)
        overlay.setScenePresented(true)
        RunLoop.main.run(until: Date().addingTimeInterval(0.35))
        XCTAssertEqual(overlay.scene.frame.minY, shown)
        XCTAssertTrue(overlay.simulation.tree === tree)
    }

    @MainActor
    func testFirstPartOfSwipeFadesSceneAndCancellationRestoresIt() throws {
        _ = NSApplication.shared
        let displays = Displays()
        displays.update(screens: NSScreen.screens)
        let screen = try XCTUnwrap(NSScreen.screens.first { $0.displayID == WindowTracker.dockDisplay() })
        let overlay = try XCTUnwrap(ScreenSnow(screen: screen, device: XCTUnwrap(MTLCreateSystemDefaultDevice()),
                                               displays: displays, surfaces: { [.dock] }))
        defer { overlay.close() }
        overlay.updateTreeDisplay()
        overlay.setActive(false, asleep: true)
        overlay.stepAside(true)
        RunLoop.main.run(until: Date().addingTimeInterval(0.12))
        let tree = try XCTUnwrap(overlay.simulation.tree)
        overlay.setScenePresented(true)
        RunLoop.main.run(until: Date().addingTimeInterval(0.35))
        let shown = overlay.scene.frame.minY
        overlay.followSceneSwipe(fullScreenShare: 0.025)
        XCTAssertGreaterThan(overlay.scene.alphaValue, 0.90)
        XCTAssertLessThan(overlay.scene.alphaValue, 0.97)
        XCTAssertLessThan(overlay.scene.frame.minY, shown)
        overlay.followSceneSwipe(fullScreenShare: 0.4)
        XCTAssertEqual(overlay.scene.alphaValue, 0.36, accuracy: 0.01)
        overlay.setScenePresented(true)
        RunLoop.main.run(until: Date().addingTimeInterval(0.35))
        XCTAssertEqual(overlay.scene.alphaValue, 1, accuracy: 0.01)
        XCTAssertEqual(overlay.scene.frame.minY, shown)
        XCTAssertTrue(tree === overlay.simulation.tree)
    }

    @MainActor
    func testVisibleDock() throws {
        guard ProcessInfo.processInfo.environment["SNOWHUSH_LIVE_TEST"] == "1" else {
            throw XCTSkip("Set SNOWHUSH_LIVE_TEST=1 with the bottom Dock visible")
        }
        _ = NSApplication.shared
        let current = NSScreen.screens
        let screen = try XCTUnwrap(current.first { $0.displayID == WindowTracker.dockDisplay() })
        let displays = Displays()
        displays.update(screens: current)
        let tracker = WindowTracker(displays: displays)
        tracker.screen = CGDisplayBounds(try XCTUnwrap(screen.displayID))
        tracker.display = screen.displayID
        tracker.primaryHeight = current.first!.frame.height
        tracker.menuBarHeight = screen.frame.maxY - screen.visibleFrame.maxY
        tracker.collects = [.dock]
        let update = tracker.poll(now: CACurrentMediaTime(), eager: true)
        print("dock initially", tracker.dockFrame as Any, "fullscreen", tracker.fullScreenInView,
              "areas", update?.surfaces.count as Any, "desktop", screen.visibleFrame)
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        let overlay = try XCTUnwrap(ScreenSnow(screen: screen, device: device, displays: displays, surfaces: { [.dock] }))
        defer { overlay.close() }
        overlay.simulation.intensity = 0.3
        overlay.updateTreeDisplay()
        overlay.shoveling = true
        RunLoop.main.run(until: Date().addingTimeInterval(3.2))
        XCTAssertTrue(overlay.scene.ignoresMouseEvents && overlay.window.ignoresMouseEvents && overlay.dock.window.ignoresMouseEvents)
        XCTAssertLessThan(overlay.scene.level.rawValue, Int(CGWindowLevelForKey(.dockWindow)))
        let tree = try XCTUnwrap(overlay.simulation.tree)
        XCTAssertGreaterThan(tree.base.y, -1)
        let stage = try XCTUnwrap(overlay.scene.contentView)
        let view = try XCTUnwrap(stage.subviews.compactMap { $0 as? DockGameView }.first)
        let treeView = try XCTUnwrap(stage.subviews.compactMap { $0 as? TreeView }.first)
        _ = tracker.poll(now: CACurrentMediaTime(), eager: true)
        print("dock now", tracker.dockFrame as Any, "fullscreen", tracker.fullScreenInView,
              "covered", overlay.covered, "playing", view.frame)
        if ProcessInfo.processInfo.environment["SNOWHUSH_HIDDEN_TEST"] == "1" {
            XCTAssertTrue(overlay.covered)
            XCTAssertTrue(treeView.isHidden)
            XCTAssertEqual(overlay.scene.alphaValue, 0)
            overlay.overFullScreen = true
            XCTAssertTrue(treeView.isHidden)
            XCTAssertEqual(overlay.scene.alphaValue, 0)
            overlay.overFullScreen = false
            XCTAssertTrue(view.isHidden)
            overlay.setActive(false, asleep: false)
            let before = tree.time
            RunLoop.main.run(until: Date().addingTimeInterval(0.9))
            XCTAssertGreaterThan(tree.time, before + 0.4)
            XCTAssertNotNil(overlay.simulation.dockSnow)
            overlay.setActive(false, asleep: true)
            let paused = tree.time
            RunLoop.main.run(until: Date().addingTimeInterval(0.5))
            XCTAssertEqual(tree.time, paused)
            return
        }
        XCTAssertFalse(view.isHidden)
        XCTAssertFalse(treeView.isHidden)
        XCTAssertEqual(overlay.scene.alphaValue, 1)
        XCTAssertTrue(stage.bounds.contains(treeView.frame))
        XCTAssertTrue(stage.bounds.contains(view.frame))
        XCTAssertGreaterThan(view.frame.width, 80)
        let dock = try XCTUnwrap(tracker.dockFrame)
        XCTAssertEqual(treeView.frame.minY, ceil(dock.maxY), accuracy: 1)
        XCTAssertEqual(CGFloat(tree.base.y), treeView.frame.minY, accuracy: 1)
        XCTAssertTrue(tree.presents.allSatisfy { CGFloat($0.bottom) >= dock.maxY - 0.5 })
        if dock.width > 400 { XCTAssertGreaterThan(view.frame.minX, CGFloat(tree.base.x) + 45) }
        let shelf = try XCTUnwrap(overlay.simulation.dockSnow)
        XCTAssertEqual(view.frame.minY, CGFloat(shelf.base.y), accuracy: 3)
        let rep = try XCTUnwrap(view.bitmapImageRepForCachingDisplay(in: view.bounds))
        view.cacheDisplay(in: view.bounds, to: rep)
        let bytes = try XCTUnwrap(rep.representation(using: .png, properties: [:]))
        try bytes.write(to: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("snowhush-dock-preview.png"))
        print("Dock stage", view.frame, "tree", treeView.frame, "display", screen.frame.size, "preview", NSTemporaryDirectory())
    }
}
