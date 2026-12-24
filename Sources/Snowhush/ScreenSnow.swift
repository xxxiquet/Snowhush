import AppKit
import MetalKit

/// The snow on one display: its overlay window, simulation and renderer, the windows tracked on it and its light.
final class ScreenSnow {
    let displayID: CGDirectDisplayID
    let window: OverlayWindow
    let dock: DockOverlay
    let simulation: SnowSimulation
    private let view: MTKView
    private let renderer: Renderer
    private let tracker: WindowTracker
    private let displays: Displays
    private let light = SceneLight()
    /// The snow lying in the wallpaper, in windows of its own at the desktop's level.
    let picture: PictureSnow?
    private(set) var screen: NSScreen
    /// Awake and showing; at rest with nothing to draw, the view may still be paused.
    private var active = true
    /// An app in full screen on this display: the snow fades out of its way and waits until it goes.
    private(set) var covered = false
    /// A full-screen app's Space is the current one here, though Mission Control may still show over it.
    private var fullScreenCurrent = false
    /// The snow stays over full-screen apps instead of fading out of their way.
    var overFullScreen = false {
        didSet {
            guard overFullScreen != oldValue else { return }
            following = false
            arriving = false
            goneFullScreenAt = -10
            fullScreenSpaces = nil
            checkCovered()
            activityChanged()
        }
    }
    /// Mission Control shows over a full-screen app's Space, picked in it or opened from it: the snow stays until
    /// the app fills the screen.
    private var exposed = false
    private var exposedSeenAt: CFTimeInterval = 0
    /// Mission Control can drop out of the window list for a moment as it moves to a full-screen app's Space: the
    /// app covers the snow only once Mission Control has stayed away a little while.
    private var coverAfter: CFTimeInterval = 0
    /// Swiped away from the full-screen app, its Space still current while the desktop slides back in.
    private var leaving = false
    /// An app here going full screen, its Space about to slide in.
    private var arriving = false
    /// The full-screen apps' Spaces on this display at the last look.
    private var fullScreenSpaces: Set<UInt64>?
    private var spacesSeenAt: CFTimeInterval = 0
    /// When an app here last went full screen: its Space is added as the move starts, and is current only once it's in.
    private var goneFullScreenAt: CFTimeInterval = -10
    /// How much of the screen a full-screen app's Space covers as it slides, as seen without the windows tracked.
    private var swipeShare: CGFloat = 0
    private var shareSeenAt: CFTimeInterval = 0
    /// Hidden by the window server, as while an app goes full screen.
    private var occluded = false
    /// What the overlays were last faded to; nil while they follow a slide.
    private var alphaTarget: CGFloat? = 1
    /// Following a slide between a desktop and a full-screen app: how much of the snow shows, and how much it's
    /// heading for.
    private var following = false
    private var slideAlpha: CGFloat = 1
    private var slideGoal: CGFloat = 1
    private var slideFrameAt: CFTimeInterval = 0
    /// Looks for the desktop sliding back in while a full-screen app hides the snow.
    private var lookout: Timer?
    private var asleep = false
    private var closedCheckedAt: CFTimeInterval = 0
    /// Asks for the snow to be woken or put to rest again.
    var activityChanged: () -> Void = {}
    /// Faded all the way out for a full-screen app: the snow keeps falling until then.
    private var gone = false
    private var fadeEndsAt: CFTimeInterval = 0
    /// Hidden for a full-screen app: nothing to draw.
    var givesWay: Bool { (!weatherEnabled || (covered && !leaving)) && gone }
    /// Fading in or out: still drawn, though the window server may already count the overlay as hidden, as while a
    /// full-screen app picked in Mission Control zooms in.
    var fading: Bool { following || CACurrentMediaTime() < fadeEndsAt }
    /// The quickest the snow comes in and goes, in seconds from none to all of it.
    private static let fadeIn: CGFloat = 0.35
    private static let fadeOut: CGFloat = 0.15
    /// Picked in Mission Control or switched to, a full-screen app zooms in from where it was: the snow goes with it.
    private static let giveWay: CGFloat = 0.4
    var halloween = false {
        didSet {
            light.halloween = halloween
            light.invalidate()
            simulation.halloween = halloween
        }
    }
    let scene: OverlayWindow
    private let game = DockGameView()
    private var lastShelf: CGRect?
    private let shovel = ShovelView()
    var shoveling = false {
        didSet {
            simulation.shoveling = shoveling
            shovel.isHidden = !shoveling || !weatherEnabled
            wake()
        }
    }
    private var nextDisplayCheck: CFTimeInterval = 0
    private var background: Timer?
    private var lastBackgroundStep: CFTimeInterval = 0

    private var requestedModes: [Mode] = [.snow]
    private var wantsTree = true
    private var wantsPlayers = true
    private(set) var treeEnabled = false
    private(set) var playersEnabled = false
    private var hasSnowScene: Bool { treeEnabled || playersEnabled }
    private var weatherEnabled: Bool { !requestedModes.isEmpty }

    func configureScene(modes: [Mode], tree: Bool, players: Bool) {
        let wasEnabled = weatherEnabled
        requestedModes = modes
        wantsTree = tree
        wantsPlayers = players
        updateTreeDisplay()
        if weatherEnabled != wasEnabled {
            following = false
            swipeShare = 0
            restartLookout()
            shovel.isHidden = !shoveling || !weatherEnabled
            fade()
            activityChanged()
        }
        wake()
    }

    func updateTreeDisplay() {
        let canShow = requestedModes == [.snow] && displayID == WindowTracker.dockDisplay()
        let tree = canShow && wantsTree
        let people = canShow && wantsPlayers
        if treeEnabled != tree {
            treeEnabled = tree
            simulation.newYear = tree
            treeView.isHidden = !tree || scene.alphaValue <= 0
            if tree { placeTree() }
        }
        if playersEnabled != people {
            playersEnabled = people
            if !people { game.hide() }
        }
        showDesktopScene(fullScreen: Spaces.fullScreen(on: displayID)?.showing ?? tracker.fullScreenInView)
    }

    // The Dock releases its reserved height before macOS switches the current Space.
    // Keep the game alive while the whole scene slides away, including on cancelled swipes.
    private var scenePresented = false
    private var sceneFollowingSwipe = false
    private var sceneTransition: Timer?
    private var sceneFullScreen = false
    private var sceneOffset: CGFloat = 0

    func showDesktopScene(fullScreen: Bool) {
        sceneFullScreen = fullScreen
        refreshScene()
    }

    private func refreshScene() {
        if hasSnowScene && lastShelf != nil && !arriving && (!sceneFullScreen || leaving)
            && swipeShare > 0 && swipeShare < 1 {
            followSceneSwipe(fullScreenShare: swipeShare)
            return
        }
        let hiding = WindowTracker.dockRetracting
        let visible = hasSnowScene && !sceneFullScreen && !arriving && lastShelf != nil
            && !hiding && swipeShare < 1 && tracker.dockFrame != nil
        setScenePresented(visible)
    }

    /// The coverage comes from window positions during the gesture, before a new Space is current.
    func followSceneSwipe(fullScreenShare: CGFloat) {
        sceneTransition?.invalidate()
        sceneTransition = nil
        sceneFollowingSwipe = true
        game.acceptsGrabs = false
        game.buriedPlayer.isHidden = true
        let uncovered = 1 - min(1, max(0, fullScreenShare))
        let opacity = uncovered * uncovered
        treeView.isHidden = !treeEnabled || opacity <= 0
        if opacity <= 0 { game.hide() }
        setSceneOpacity(opacity)
    }

    private func setSceneOpacity(_ opacity: CGFloat) {
        scene.alphaValue = opacity
        let travel = min(110, lastShelf?.maxY ?? 72)
        sceneOffset = ((1 - opacity) * travel).rounded()
        fitScene()
    }

    func setScenePresented(_ visible: Bool) {
        guard visible != scenePresented || sceneFollowingSwipe else { return }
        scenePresented = visible
        sceneFollowingSwipe = false
        sceneTransition?.invalidate()
        game.acceptsGrabs = false
        game.buriedPlayer.isHidden = true
        if visible { treeView.isHidden = !treeEnabled }
        let start = CACurrentMediaTime()
        let from = scene.alphaValue
        let target: CGFloat = visible ? 1 : 0
        let duration = max(0.06, abs(target - from) * (visible ? 0.23 : 0.18))
        let timer = Timer(timeInterval: 1.0 / 60, repeats: true) { [weak self] timer in
            guard let self else { timer.invalidate(); return }
            let t = min(1, (CACurrentMediaTime() - start) / duration)
            let alpha = from + (target - from) * t * t * (3 - 2 * t)
            setSceneOpacity(t == 1 ? target : alpha)
            if t >= 1 {
                timer.invalidate()
                sceneTransition = nil
                treeView.isHidden = !visible || !treeEnabled
                if !visible || !playersEnabled { game.hide() }
                game.acceptsGrabs = visible && playersEnabled
            }
        }
        sceneTransition = timer
        RunLoop.main.add(timer, forMode: .common)
        timer.fire()
    }

    private let treeView: TreeView
    var modes: [Mode] {
        get { simulation.modes }
        set { simulation.modes = newValue; configureScene(modes: newValue, tree: wantsTree, players: wantsPlayers) }
    }

    init?(screen: NSScreen, device: MTLDevice, displays: Displays, surfaces: @escaping () -> Surfaces) {
        guard let displayID = screen.displayID else { return nil }
        let simulation = SnowSimulation(
            width: Float(screen.frame.width),
            height: Float(screen.frame.height),
            intensity: Float(Preferences.intensity)
        )
        simulation.thaws = Preferences.meltSnow
        let settled = Preferences.surfaces
        simulation.accumulates = !settled.isEmpty
        simulation.groundSettles = settled.contains(.ground)
        simulation.fallingOpacity = Float(Preferences.fallingOpacity)
        simulation.wind = Preferences.wind.vector
        simulation.windWanders = Preferences.windRandom
        let renderer: Renderer
        do {
            renderer = try Renderer(device: device, pixelFormat: .bgra8Unorm, simulation: simulation)
        } catch {
            NSLog("Snowhush: Metal setup failed: \(error)")
            return nil
        }
        self.displayID = displayID
        self.displays = displays
        tracker = WindowTracker(displays: displays)
        self.screen = screen
        self.simulation = simulation
        self.renderer = renderer
        window = OverlayWindow(screen: screen)
        window.behindWindows = Preferences.behindWindows
        window.showsInScreenshots = Preferences.showInScreenshots
        overFullScreen = Preferences.showOverFullScreen
        dock = DockOverlay(screen: screen, device: device)
        dock.window.showsInScreenshots = Preferences.showInScreenshots
        renderer.dockOverlay = dock
        picture = PictureSnow(screen: screen, device: device, simulation: simulation)
        picture?.showsInScreenshots = Preferences.showInScreenshots
        view = Self.makeView(device: device, size: screen.frame.size)
        scene = OverlayWindow(screen: screen, level: OverlayWindow.belowDockLevel)
        scene.alphaValue = 0
        scene.showsInScreenshots = Preferences.showInScreenshots
        treeView = TreeView(device: device)
        renderer.treeView = treeView

        // The closures below name the properties through self: init's own `renderer` and `simulation` would be captured
        // instead, and the renderer would keep itself, and the simulation, alive after the display is gone.
        renderer.cursorLocation = { [unowned self] in
            // Notification Center is in front of the snow then, which the pointer over it can't reach.
            if window.notificationLevel != nil && tracker.notificationCoversPointer { return SIMD2(-10_000, -10_000) }
            let mouse = NSEvent.mouseLocation
            let point = CGPoint(x: mouse.x - window.frame.minX, y: mouse.y - window.frame.minY)
            if shoveling && weatherEnabled { shovel.follow(point, inside: self.screen.frame.contains(mouse)) }
            return SIMD2(Float(point.x), Float(point.y))
        }
        renderer.windowSurfaces = { [unowned self] now in
            // Behind the windows the snow still settles on them: what lies on a window's top edge is above it, in
            // plain view.
            let settled = surfaces()
            if now >= nextDisplayCheck {
                nextDisplayCheck = now + 0.4
                updateTreeDisplay()
            }
            let tracked = hasSnowScene || !settled.isDisjoint(with: .tracked)
            tracker.collects = settled.intersection(.tracked)
            let update = tracked ? tracker.poll(now: now, eager: NSEvent.pressedMouseButtons != 0) : nil
            game.edges = tracker.playEdges
            self.renderer.dockVisible = tracker.dockFrame != nil
            self.renderer.groundBelowDock = !window.behindWindows && (tracker.dockFrame != nil || lastShelf != nil)
            let shelf = tracker.dockFrame ?? (lastShelf == nil ? update?.surfaces.first(where: \.isDock)?.frame : nil)
            if hasSnowScene, let frame = shelf, frame.height > 4, frame != lastShelf {
                lastShelf = frame
                placeTree()
            }
            window.notificationLevel = tracked ? tracker.notificationLevel : nil
            watchForFullScreen(now: now)
            if hasSnowScene { refreshScene() }
            guard tracked else { return nil }
            forgetClosed(now: now)
            for (id, display) in update?.handed ?? [:] { displays.hand(id, from: self, to: display) }
            self.simulation.windowFrames = tracker.covers.map { SIMD4(Float($0.minX), Float($0.minY), Float($0.maxX), Float($0.maxY)) }
            return update
        }
        renderer.borrowedSnow = { [unowned self] in
            surfaces().contains(.windows) ? displays.borrowed(by: self) : []
        }
        renderer.stepped = { [unowned self] in
            displays.pass(from: self)
            guard hasSnowScene else { game.hide(); return }
            let visible = scene.alphaValue > 0 || scenePresented
            if playersEnabled {
                game.snowLight = light.light
                game.advance(shelf: lastShelf, simulation: simulation, visible: visible)
            }
            if visible { placeTree(); fitScene() }
        }
        renderer.sceneLight = { [unowned self] now in
            light.update(screen: self.screen, now: now)
            return (light.light, light.shadowTint, light.rim, light.lantern)
        }
        renderer.rest = { [unowned self] in
            guard !playersEnabled || !weatherEnabled else { return }
            view.isPaused = true
            self.renderer.releaseFrames(of: view)
        }
        simulation.stirred = { [unowned self] in wake() }
        simulation.pictureCleared = { [unowned self] in picture?.cleared() }
        simulation.pictureChanged = { [unowned self] in picture?.refresh() }
        picture?.frost = settled.contains(.wallpaper)
        picture?.depth = Preferences.depth
        picture?.wanted = settled.contains(.wallpaper) || Preferences.depth
        renderer.interactiveFrameRate = Self.interactiveFrameRate(of: screen)
        measure()
        view.delegate = renderer
        // The tree goes under the snow, so the drift covers its foot and the snow falls in front of it.
        let content = NSView(frame: CGRect(origin: .zero, size: screen.frame.size))
        content.wantsLayer = true
        content.autoresizingMask = [.width, .height]
        content.addSubview(view)
        content.addSubview(game.buriedPlayer)
        content.addSubview(shovel)
        let stage = NSView(frame: .zero)
        stage.wantsLayer = true
        scene.contentView = stage
        fitScene()
        stage.addSubview(game)
        stage.addSubview(treeView)
        scene.orderFrontRegardless()
        window.contentView = content
        window.orderFrontRegardless()
        checkCovered()
    }

    func fit(to screen: NSScreen) {
        self.screen = screen
        window.setFrame(screen.frame, display: true)
        dock.fit(to: screen)
        fitScene()
        Renderer.fitDrawable(of: view)
        placeTree()
        simulation.resize(width: Float(screen.frame.width), height: Float(screen.frame.height))
        picture?.fit(to: screen)
        light.invalidate()
        renderer.interactiveFrameRate = Self.interactiveFrameRate(of: screen)
        measure()
        checkCovered()
    }

    private func fitScene() {
        var strip = screen.frame
        strip.origin.y -= sceneOffset
        // Grow the strip in blocks, not once per pixel of accumulating snow.
        let treeTop = ceil(treeView.frame.maxY / 64) * 64
        strip.size.height = min(strip.height, max(340, treeTop, game.neededHeight))
        if strip != scene.frame { scene.setFrame(strip, display: false) }
    }

    private func placeTree() {
        guard treeEnabled else { return }
        simulation.placeTree(on: lastShelf)
        let stand = simulation.treeStand
        let extent = ChristmasTree.extent
        // Clip the entrance at the shelf so nothing appears through the glass or underneath it.
        let foot = simulation.tree?.base.y ?? stand.y
        let bottom = stand.y
        let height = max(extent.w, ceil((foot - bottom + 215) / 32) * 32)
        let frame = CGRect(x: max(0, CGFloat(stand.x + extent.x)), y: CGFloat(bottom),
                           width: CGFloat(extent.z - extent.x), height: CGFloat(height))
        guard treeView.frame != frame || treeView.metalLayer.contentsScale != screen.backingScaleFactor else { return }
        treeView.fit(frame, scale: screen.backingScaleFactor)
        fitScene()
    }

    private static func interactiveFrameRate(of screen: NSScreen) -> Int {
        min(max(screen.maximumFramesPerSecond, 60), 120)
    }

    var maxFrameRate: Bool {
        get { renderer.maxFrameRate }
        set { renderer.maxFrameRate = newValue }
    }

    func apply(_ budget: PowerBudget) {
        renderer.budget = budget
        simulation.density = budget == .saver ? 0.75 : 1
    }

    /// `asleep` with the screens off, locked or switched away from. Inactive, nothing is seen, so the frames are given
    /// back.
    func setActive(_ active: Bool, asleep: Bool) {
        if asleep != self.asleep {
            self.asleep = asleep
            restartLookout()
        }
        self.active = active
        picture?.setActive(!asleep)
        setBackground(!active && !asleep && weatherEnabled)
        if !active && sceneTransition == nil { game.hide() }
        if !active { renderer.releaseFrames(of: view) }
        guard view.isPaused == active else { return }
        if active { Renderer.fitDrawable(of: view) }
        view.isPaused = !active
        if active { renderer.resetClock() }
    }

    // Advance the same physics without requesting full-size Metal frames or tracking the hidden cursor.
    private func setBackground(_ enabled: Bool) {
        guard enabled != (background != nil) else { return }
        background?.invalidate()
        background = nil
        simulation.resetPointer()
        guard enabled else { return }
        // The first visible frame may still be minutes away if we launched in full screen.
        if simulation.dockSnow == nil, let update = renderer.windowSurfaces(CACurrentMediaTime()) {
            simulation.updateWindows(update.surfaces, interval: update.interval, parked: update.parked,
                                     elsewhere: update.elsewhere, sliding: update.sliding)
        }
        lastBackgroundStep = CACurrentMediaTime()
        let timer = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in
            guard let self, !active, !asleep else { return }
            let now = CACurrentMediaTime()
            let elapsed = now - lastBackgroundStep
            lastBackgroundStep = now
            updateTreeDisplay()
            simulation.celebration = treeEnabled ? NewYear.celebration() : nil
            simulation.advanceHidden(seconds: elapsed)
            if playersEnabled && sceneTransition == nil && !sceneFollowingSwipe { game.advance(shelf: lastShelf, simulation: simulation, visible: false) }
            if !treeView.isHidden && scene.occlusionState.contains(.visible) {
                placeTree()
                renderer.drawTreeOnly(now: now)
            }
            displays.pass(from: self)
        }
        timer.tolerance = 0.04
        RunLoop.main.add(timer, forMode: .common)
        background = timer
    }

    private func wake() {
        picture?.wake()
        guard active, view.isPaused else { return }
        Renderer.fitDrawable(of: view)
        view.isPaused = false
        renderer.resetClock()
    }

    /// Now and then the snow kept for windows away lets go of those that closed there.
    private func forgetClosed(now: CFTimeInterval) {
        guard now - closedCheckedAt >= 5 else { return }
        closedCheckedAt = now
        let away = simulation.awayIDs
        guard !away.isEmpty else { return }
        simulation.forgetClosed(keeping: WindowTracker.open(among: away))
    }

    func dropWindowSnow() {
        simulation.updateWindows([], interval: 0.1)
        simulation.windowFrames = []
        tracker.reset()
    }

    /// Going full screen, an app adds its Space as the move starts, though it is the current one only once the app is
    /// in. Swiped between a desktop and a full-screen app, the snow follows the desktop: as much of it shows as the
    /// square of the desktop's share of the screen, so it is faint while the app fills most of it.
    private func watchForFullScreen(now: CFTimeInterval) {
        guard weatherEnabled else { return }
        if now - spacesSeenAt >= 1.0 / 30 {
            spacesSeenAt = now
            if let spaces = Spaces.fullScreen(on: displayID)?.spaces {
                if let known = fullScreenSpaces, !spaces.isSubset(of: known) { goneFullScreenAt = now }
                fullScreenSpaces = spaces
            }
        }
        if !covered {
            // Window tracking for settling snow can be idle for 200 ms. Read the
            // progress separately on each frame even with all surfaces disabled.
            swipeShare = (fullScreenSpaces ?? []).isEmpty ? 0 : tracker.readFullScreenShare(now: now)
        }
        guard !overFullScreen else { return }
        if covered {
            // Still drawn while fading out under the app: the lookout watches for the desktop until it comes back.
            guard leaving else { return }
            if now - shareSeenAt >= 1.0 / 30 {
                shareSeenAt = now
                guard let shown = tracker.desktopShare(now: now), shown > 0 else {
                    setLeaving(false)
                    return
                }
                swipeShare = 1 - shown
                slideGoal = shown * shown
            }
            follow(now: now)
            return
        }
        if fullScreenCurrent && now - exposedSeenAt >= 1.0 / 30 {
            exposedSeenAt = now
            checkCovered()
            if covered {
                activityChanged()
                return
            }
        }
        let share = swipeShare
        let entering = now - goneFullScreenAt < 1
        if entering != arriving {
            arriving = entering
            if arriving { following = false }
            fade()
        }
        guard !arriving, share > 0 || following else { return }
        if !following { startFollowing(now: now) }
        slideGoal = (1 - share) * (1 - share)
        follow(now: now)
        if share == 0 && slideAlpha >= 0.999 {
            following = false
            fade()
        }
    }

    /// The overlays sit in a Space of their own that shows over every other, full-screen apps' too.
    private func checkCovered() {
        let now = CACurrentMediaTime()
        let was = covered
        let wasFullScreen = fullScreenCurrent
        let fullScreen = Spaces.fullScreen(on: displayID)?.showing ?? tracker.fullScreenInView
        showDesktopScene(fullScreen: fullScreen)
        fullScreenCurrent = !overFullScreen && fullScreen
        if fullScreenCurrent && !wasFullScreen && !was { coverAfter = now + 0.2 }
        exposed = fullScreenCurrent && (now < coverAfter || tracker.missionControlShows(now: now))
        covered = fullScreenCurrent && !exposed
        if covered != was {
            fullScreenSpaces = nil
            leaving = false
            restartLookout()
        }
        if covered && !was { following = false }
        if was && !covered {
            arriving = false
            goneFullScreenAt = -10
        }
        fade()
    }

    private func setLeaving(_ next: Bool) {
        guard next != leaving else { return }
        leaving = next
        if leaving {
            startFollowing(now: CACurrentMediaTime())
            shareSeenAt = 0
        } else {
            following = false
        }
        fade()
        activityChanged()
    }

    private func startFollowing(now: CFTimeInterval) {
        following = true
        slideAlpha = window.alphaValue
        slideFrameAt = now
        fade()
    }

    private func follow(now: CFTimeInterval) {
        guard following else { return }
        let dt = CGFloat(min(now - slideFrameAt, 0.05))
        slideFrameAt = now
        // Caught late in a quick swipe, the desktop is nearly in: the snow still comes in at its own pace.
        let step = (slideGoal - slideAlpha) * min(1, dt / 0.08)
        slideAlpha += min(max(step, -dt / Self.fadeOut), dt / Self.fadeIn)
        guard abs(window.alphaValue - slideAlpha) > 0.002 else { return }
        window.alphaValue = slideAlpha
        dock.window.alphaValue = slideAlpha
    }

    private func restartLookout() {
        lookout?.invalidate()
        lookout = covered && !asleep && weatherEnabled ? startLookout() : nil
    }

    /// Nothing is drawn under a full-screen app, so read the window list for the desktop
    /// coming back, to bring the snow in with it; drawn again, the snow keeps watching each frame.
    private func startLookout() -> Timer {
        var lastCheck: CFTimeInterval = 0
        let timer = Timer(timeInterval: 1.0 / 18, repeats: true) { [weak self] _ in
            guard let self, covered, !leaving, !asleep else { return }
            let now = CACurrentMediaTime()
            guard WindowTracker.recentTrackpadGesture || now - lastCheck >= 0.24 else { return }
            lastCheck = now
            if tracker.missionControlShows(now: now) {
                checkCovered()
                activityChanged()
                return
            }
            if let shown = tracker.desktopShare(now: now), shown > 0 { setLeaving(true) }
        }
        timer.tolerance = 0.01
        RunLoop.main.add(timer, forMode: .common)
        return timer
    }

    /// Gone full screen, the window server hides the overlays for the move and shows them again once the app is in:
    /// they vanish while hidden, so they come back already gone.
    private func fade() {
        if following && weatherEnabled {
            alphaTarget = nil
            return
        }
        let out = !weatherEnabled || covered || arriving || occluded
        let target: CGFloat = out ? 0 : 1
        if target != alphaTarget {
            alphaTarget = target
            gone = false
            let duration = occluded ? 0 : covered && !arriving ? Self.giveWay : out ? Self.fadeOut : 0.25
            fadeEndsAt = CACurrentMediaTime() + duration
            NSAnimationContext.runAnimationGroup { context in
                context.duration = duration
                window.animator().alphaValue = target
                dock.window.animator().alphaValue = target
            }
        }
        finishFade()
    }

    /// An animation may be lost, as on an overlay just put on screen: once the fade's time is up its end is set
    /// outright, and under a full-screen app the snow is put to rest.
    private func finishFade() {
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0, fadeEndsAt - CACurrentMediaTime()) + 0.02) { [weak self] in
            guard let self, !following, let target = alphaTarget, CACurrentMediaTime() >= fadeEndsAt else { return }
            if window.alphaValue != target || dock.window.alphaValue != target {
                window.alphaValue = target
                dock.window.alphaValue = target
            }
            guard (!weatherEnabled || (covered && !leaving)), !gone, target == 0 else { return }
            gone = true
            activityChanged()
        }
    }

    func occlusionChanged() {
        let hidden = !window.occlusionState.contains(.visible)
        guard hidden != occluded else { return }
        occluded = hidden
        if hidden {
            fade()
        } else {
            checkCovered()
            if covered && !leaving, let shown = tracker.desktopShare(now: CACurrentMediaTime()), shown > 0 { setLeaving(true) }
        }
    }

    func spaceChanged() {
        checkCovered()
        simulation.spaceChanged()
        picture?.spaceChanged()
        light.invalidate()
        watchWindows()
        window.holdInPlace()
        dock.window.holdInPlace()
        scene.holdInPlace()
    }

    /// Out of the screenshot tool's way, or back in place.
    func stepAside(_ aside: Bool) {
        picture?.stepAside(aside)
        if aside {
            window.orderOut(nil)
            dock.window.orderOut(nil)
            game.hide()
            scene.orderOut(nil)
        } else {
            window.orderFrontRegardless()
            dock.window.orderFrontRegardless()
            scene.orderFrontRegardless()
        }
    }

    func watchWindows() {
        tracker.watchClosely(now: CACurrentMediaTime())
    }

    func close() {
        sceneTransition?.invalidate()
        lookout?.invalidate()
        active = false
        view.isPaused = true
        view.delegate = nil
        window.orderOut(nil)
        background?.invalidate()
        game.close()
        scene.orderOut(nil)
        dock.close()
        picture?.close()
    }

    /// Window bounds come in global coordinates with the origin at the top left of the primary display.
    private func measure() {
        let primaryHeight = NSScreen.screens.first?.frame.height ?? screen.frame.height
        let frame = screen.frame
        tracker.display = displayID
        tracker.screen = CGRect(x: frame.minX, y: primaryHeight - frame.maxY, width: frame.width, height: frame.height)
        tracker.primaryHeight = primaryHeight
        tracker.menuBarHeight = frame.maxY - screen.visibleFrame.maxY
        tracker.reset()
        let others = NSScreen.screens.map(\.frame).filter { $0 != frame && $0.maxY > frame.minY && $0.minY < frame.maxY }
        simulation.walls = (
            left: !others.contains { abs($0.maxX - frame.minX) < 1 },
            right: !others.contains { abs($0.minX - frame.maxX) < 1 }
        )
        simulation.openSides = (!simulation.walls.left, !simulation.walls.right)
        simulation.neighbours = displays.spanning ? simulation.openSides : (false, false)
    }

    private static func makeView(device: MTLDevice, size: CGSize) -> MTKView {
        let view = MTKView(frame: CGRect(origin: .zero, size: size), device: device)
        view.wantsLayer = true
        view.layer?.isOpaque = false
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColorMake(0, 0, 0, 0)
        view.framebufferOnly = true
        view.preferredFramesPerSecond = 30
        view.autoresizingMask = [.width, .height]
        view.autoResizeDrawable = false
        Renderer.fitDrawable(of: view)
        return view
    }
}

/// The New Year's tree's own layer, drawn at the screen's full resolution: the snow is drawn at one pixel a point.
final class TreeView: NSView {
    let metalLayer = CAMetalLayer()

    init(device: MTLDevice) {
        super.init(frame: .zero)
        metalLayer.device = device
        metalLayer.pixelFormat = .bgra8Unorm
        metalLayer.isOpaque = false
        metalLayer.framebufferOnly = true
        wantsLayer = true
        isHidden = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }

    override func makeBackingLayer() -> CALayer { metalLayer }

    func fit(_ frame: CGRect, scale: CGFloat) {
        if self.frame.size == frame.size && metalLayer.contentsScale == scale {
            setFrameOrigin(frame.origin)
            return
        }
        self.frame = frame
        metalLayer.contentsScale = scale
        metalLayer.drawableSize = CGSize(width: frame.width * scale, height: frame.height * scale)
    }
}

extension NSScreen {
    var displayID: CGDirectDisplayID? {
        (deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)?.uint32Value
    }
}
