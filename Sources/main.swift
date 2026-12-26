// Desktop Snow — gentle snowfall drawn over your Mac's screens.
// A menu bar app: clicks pass straight through the snow.

import AppKit
import Combine
import IOKit.pwr_mgt
import QuartzCore
import ServiceManagement
import SwiftUI

// MARK: - Diagnostics

/// A tiny timestamped log at ~/Library/Logs/DesktopSnow.log.
enum SnowLog {
    static let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Logs/DesktopSnow.log")
    static func write(_ message: String) {
        let line = "\(Date().formatted(.iso8601.time(includingFractionalSeconds: true))) \(message)\n"
        if let handle = try? FileHandle(forWritingTo: url) {
            handle.seekToEndOfFile(); handle.write(Data(line.utf8)); try? handle.close()
        } else {
            try? Data(line.utf8).write(to: url)
        }
    }
}

// MARK: - Overlay space

/// A private, always-on-top "space" from the window server. Windows in it are
/// not part of Mission Control's Space-switch animation, so the snow keeps
/// falling straight through a swipe (the technique notch utilities use).
/// Loaded at run time; if anything is missing, the app falls back to ordinary
/// all-Spaces windows.
final class OverlaySpace {
    private typealias DefaultConnection = @convention(c) () -> UInt32
    private typealias SpaceCreate = @convention(c) (UInt32, Int32, CFDictionary?) -> UInt64
    private typealias SpaceSetLevel = @convention(c) (UInt32, UInt64, Int32) -> Void
    private typealias WindowsToSpaces = @convention(c) (UInt32, CFArray, CFArray) -> Void
    private typealias Spaces = @convention(c) (UInt32, CFArray) -> Void
    private typealias SpaceDestroy = @convention(c) (UInt32, UInt64) -> Void
    private typealias SpacesForWindows = @convention(c) (UInt32, Int32, CFArray) -> Unmanaged<CFArray>?

    private let connection: UInt32
    private let space: UInt64
    private let addWindows: WindowsToSpaces
    private let removeWindows: WindowsToSpaces
    private let destroy: SpaceDestroy
    private let spacesForWindows: SpacesForWindows

    init?() {
        guard let lib = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY) else { return nil }
        func load<T>(_ name: String, as _: T.Type) -> T? {
            dlsym(lib, name).map { unsafeBitCast($0, to: T.self) }
        }
        guard let conn = load("_CGSDefaultConnection", as: DefaultConnection.self),
              let create = load("CGSSpaceCreate", as: SpaceCreate.self),
              let setLevel = load("CGSSpaceSetAbsoluteLevel", as: SpaceSetLevel.self),
              let add = load("CGSAddWindowsToSpaces", as: WindowsToSpaces.self),
              let remove = load("CGSRemoveWindowsFromSpaces", as: WindowsToSpaces.self),
              let show = load("CGSShowSpaces", as: Spaces.self),
              let destroy = load("CGSSpaceDestroy", as: SpaceDestroy.self),
              let spacesFor = load("CGSCopySpacesForWindows", as: SpacesForWindows.self) else { return nil }
        connection = conn()
        space = create(connection, 1, nil)
        guard space != 0 else { return nil }
        setLevel(connection, space, 100)
        show(connection, [NSNumber(value: space)] as CFArray)
        addWindows = add
        removeWindows = remove
        self.destroy = destroy
        spacesForWindows = spacesFor
        SnowLog.write("overlay space ready")
    }

    /// Moves the window into the overlay and out of every ordinary Space, so
    /// leaving a Space (a full-screen one especially) never stops it drawing.
    func add(_ window: NSWindow) {
        let ids = [NSNumber(value: window.windowNumber)] as CFArray
        addWindows(connection, ids, [NSNumber(value: space)] as CFArray)
        let others = spaces(of: window).filter { $0 != space }
        if !others.isEmpty { removeWindows(connection, ids, others.map { NSNumber(value: $0) } as CFArray) }
    }

    /// Every Space the window belongs to (all kinds).
    func spaces(of window: NSWindow) -> [UInt64] {
        let ids = [NSNumber(value: window.windowNumber)] as CFArray
        guard let list = spacesForWindows(connection, 0x7, ids)?.takeRetainedValue() as? [NSNumber] else { return [] }
        return list.map(\.uint64Value)
    }

    var id: UInt64 { space }

    func remove(_ window: NSWindow) {
        removeWindows(connection, [NSNumber(value: window.windowNumber)] as CFArray, [NSNumber(value: space)] as CFArray)
    }

    deinit { destroy(connection, space) }
}

// MARK: - Snow simulation

/// A soft round flake with a faint baked-in shadow, so white snow still reads
/// over white windows (cheaper than a live shadow on every frame).
func makeFlakeImage(size: Int) -> CGImage? {
    let space = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                              space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    let c = CGPoint(x: CGFloat(size) / 2, y: CGFloat(size) / 2)
    let r = CGFloat(size) / 2
    let shadow = CGGradient(colorsSpace: space, colors: [CGColor(gray: 0, alpha: 0.22), CGColor(gray: 0, alpha: 0)] as CFArray, locations: [0.45, 1])!
    ctx.drawRadialGradient(shadow, startCenter: c, startRadius: 0, endCenter: c, endRadius: r, options: [])
    let white = CGGradient(colorsSpace: space, colors: [CGColor(red: 1, green: 1, blue: 1, alpha: 1),
                                                       CGColor(red: 1, green: 1, blue: 1, alpha: 0.85),
                                                       CGColor(red: 1, green: 1, blue: 1, alpha: 0)] as CFArray,
                           locations: [0, 0.55, 1])!
    ctx.drawRadialGradient(white, startCenter: c, startRadius: 0, endCenter: c, endRadius: r * 0.72, options: [])
    return ctx.makeImage()
}

/// One flake and its planned path: points every `SnowField.h` seconds across
/// the current chunk and the next one.
struct Flake {
    let id: Int
    var x: CGFloat, y: CGFloat // where the plan ends
    var vx: CGFloat // sideways speed: eases toward the wind, so flakes have inertia
    let size: CGFloat, speed: CGFloat
    let swayAmp: CGFloat, swayFreq: CGFloat, phase: CGFloat
    let alpha: Float
    var fadeStart: CFTimeInterval? // for flakes added mid-screen
    var settles = false // may come to rest on a window
    var landed: Int? // the window it rests on
    var hidden = false // its window moved away from under it
    var current: [CGPoint] = []
    var next: [CGPoint] = []
}

/// The wind, shared by every screen: a breeze that slowly strengthens and
/// eases, plus gusts that sweep across the screen from the upwind side.
/// It can be read at any planned moment, not just now.
final class Wind {
    private struct Gust { var start: CFTimeInterval; var duration: CFTimeInterval; var strength: CGFloat }
    private var gusts: [Gust] = []
    private var nextGust: CFTimeInterval = 0
    /// How fast a gust front travels across the screen, in points per second.
    private let frontSpeed: CGFloat = 700

    /// Decide the gusts that start before `end`.
    func plan(until end: CFTimeInterval) {
        if nextGust == 0 { nextGust = end + .random(in: 4...9) }
        while end >= nextGust {
            gusts.append(Gust(start: nextGust, duration: .random(in: 3...6), strength: .random(in: 35...95)))
            nextGust += .random(in: 8...20)
        }
        // Keep a gust until its front has crossed even a wide screen.
        gusts.removeAll { end > $0.start + $0.duration + 10 }
    }

    /// The breeze everywhere: always blowing a little to the right.
    func breeze(at time: CFTimeInterval) -> CGFloat {
        let t = CGFloat(time)
        return 16 + 9 * sin(t * 2 * .pi / 23) + 6 * sin(t * 2 * .pi / 41 + 1.3)
    }

    /// How strongly gusts are blowing at `x` (0 when calm).
    func gust(atX x: CGFloat, time: CFTimeInterval) -> CGFloat {
        var total: CGFloat = 0
        for g in gusts {
            // The front reaches this x a little later than the left edge.
            let local = time - g.start - CFTimeInterval(max(x, 0) / frontSpeed)
            guard local > 0, local < g.duration else { continue }
            let s = sin(CGFloat(local / g.duration) * .pi) // smooth rise and fall
            total += g.strength * s * s
        }
        return total
    }
}

/// The snowfall on one screen, planned ahead in one-second chunks. It lives
/// apart from any window, so windows can be swapped after a Space switch
/// without the snow resetting.
final class SnowField {
    static let chunk: CFTimeInterval = 1
    static let steps = 8
    static let h = chunk / Double(steps)

    let size: CGSize
    private(set) var flakes: [Flake] = []
    private(set) var start: CFTimeInterval // of the current chunk
    private let wind: Wind
    private var lastID = 0
    var amount: Double
    /// Where a flake falling between two points comes to rest, if anywhere.
    var landing: ((CGPoint, CGPoint) -> (window: Int, point: CGPoint)?)?
    private(set) var landings: [(time: CFTimeInterval, window: Int, x: CGFloat, flake: CGFloat)] = []

    // Far, middle, near: smaller and slower far away, bigger and quicker close up.
    private static let depths: [(size: ClosedRange<CGFloat>, speed: ClosedRange<CGFloat>, alpha: ClosedRange<Float>, share: Double)] = [
        (5...9, 28...46, 0.45...0.65, 0.53),
        (9...14, 46...72, 0.65...0.85, 0.33),
        (14...21, 72...105, 0.85...0.98, 0.14),
    ]

    init(size: CGSize, amount: Double, wind: Wind, now: CFTimeInterval) {
        (self.size, self.amount, self.wind, self.start) = (size, amount, wind, now)
        topUp(fadeFrom: nil) // start already snowing
    }

    var target: Int { Int((Double(size.width * size.height) / 1_000_000 * 230 * amount).rounded()) }

    /// Adds missing flakes, scattered over the screen and the strip just above
    /// it, so the top doesn't thin out while the first ones fall.
    func topUp(fadeFrom: CFTimeInterval?) {
        wind.plan(until: start + 2 * Self.chunk)
        while flakes.count < target {
            let pick = Double.random(in: 0..<1)
            let d = pick < Self.depths[0].share ? Self.depths[0]
                  : pick < Self.depths[0].share + Self.depths[1].share ? Self.depths[1] : Self.depths[2]
            lastID += 1
            var f = Flake(id: lastID, x: .random(in: -20...size.width + 20), y: .random(in: -30...size.height + 55), vx: 0,
                          size: .random(in: d.size), speed: .random(in: d.speed),
                          swayAmp: .random(in: 3...12), swayFreq: .random(in: 0.3...0.9), phase: .random(in: 0...(2 * .pi)),
                          alpha: .random(in: d.alpha), fadeStart: fadeFrom)
            launch(&f, at: start)
            f.current = path(&f, from: start)
            f.next = path(&f, from: start + Self.chunk)
            flakes.append(f)
        }
    }

    /// Stops the snow at once; whoever draws it fades the last flakes out.
    func clear() { flakes = []; landings = [] }

    /// Moves on to the chunk containing `now`. True if the plan changed.
    func advance(to now: CFTimeInterval) -> Bool {
        guard now >= start + Self.chunk else { return false }
        if now > start + 4 * Self.chunk { start = now - Self.chunk } // slept or stalled: carry on from here
        while now >= start + Self.chunk {
            start += Self.chunk
            let from = start + Self.chunk
            wind.plan(until: from + Self.chunk)
            for i in flakes.indices.reversed() {
                flakes[i].current = flakes[i].next
                if isGone(flakes[i]) {
                    // Already off screen at the end of `current`.
                    if flakes.count > target, flakes[i].landed != nil || flakes[i].current.allSatisfy({ $0.y < -20 }) { flakes.remove(at: i); continue }
                    if flakes.count <= target { recycle(&flakes[i], at: from) }
                }
                flakes[i].next = path(&flakes[i], from: from)
            }
        }
        topUp(fadeFrom: now)
        return true
    }

    private func isGone(_ f: Flake) -> Bool { f.landed != nil || f.y < -30 || f.x > size.width + 80 || f.x < -size.width * 0.6 }

    /// Sends a flake that has left the screen back in above the top edge.
    private func recycle(_ f: inout Flake, at time: CFTimeInterval) {
        // Enter from the upwind side so a strong wind never leaves part of the screen bare.
        let drift = (wind.breeze(at: time) + wind.gust(atX: 0, time: time)) * size.height / 60
        let lo = max(-40 - drift * 0.9, -size.width * 0.5)
        f.x = .random(in: lo...size.width + 40)
        // Recycling happens once a chunk, so carry over how far past the edge
        // it got: flakes then arrive evenly instead of in rows.
        let past = f.landed == nil && f.y < -30 ? min(-30 - f.y, f.speed) : .random(in: 0...f.speed)
        f.y = size.height + f.speed + .random(in: 10...40) - past
        launch(&f, at: time)
    }

    /// How strongly the wind pushes a flake: big, close, fast flakes look like
    /// they move more on screen, which keeps the sense of depth.
    private func response(_ f: Flake) -> CGFloat { f.speed / 60 }

    /// Off at a slight random angle, already moving with the wind.
    private func launch(_ f: inout Flake, at time: CFTimeInterval) {
        (f.landed, f.hidden, f.settles) = (nil, false, .random(in: 0...1) < 0.45) // the rest pass in front
        f.vx = (wind.breeze(at: time) + wind.gust(atX: f.x, time: time)) * response(f) + .random(in: -0.3...0.3) * f.speed
    }

    /// Flakes that have landed by `now`, handed over once.
    func collectLandings(until now: CFTimeInterval) -> [(time: CFTimeInterval, window: Int, x: CGFloat, flake: CGFloat)] {
        let done = landings.filter { $0.time <= now }
        landings.removeAll { $0.time <= now }
        return done
    }

    /// These windows moved, so nothing can be resting on them where it was.
    func windowsMoved(_ ids: Set<Int>) -> Bool {
        var any = false
        for i in flakes.indices { if let w = flakes[i].landed, ids.contains(w), !flakes[i].hidden { flakes[i].hidden = true; any = true } }
        landings.removeAll { ids.contains($0.window) }
        return any
    }

    /// Everything the snow was resting on, or about to, has gone.
    func lift() {
        for i in flakes.indices where flakes[i].landed != nil { flakes[i].hidden = true }
        landings = []
    }

    private func path(_ f: inout Flake, from t0: CFTimeInterval) -> [CGPoint] {
        if f.landed != nil { return Array(repeating: CGPoint(x: f.x, y: f.y), count: Self.steps + 1) }
        let dt = CGFloat(Self.h), ease = 1 - exp(-dt * 1.1) // inertia: about a second to catch up with the wind
        var points: [CGPoint] = []
        points.reserveCapacity(Self.steps + 1)
        for i in 0...Self.steps {
            let t = t0 + Double(i) * Self.h
            let p = CGPoint(x: f.x + sin(f.phase + CGFloat(t) * f.swayFreq) * f.swayAmp, y: f.y)
            if f.settles, let last = points.last, let rest = landing?(last, p) {
                landings.append((t, rest.window, rest.point.x, f.size))
                (f.landed, f.x, f.y) = (rest.window, rest.point.x, rest.point.y)
                return points + Array(repeating: rest.point, count: Self.steps + 1 - points.count)
            }
            points.append(p)
            guard i < Self.steps else { break }
            let gust = wind.gust(atX: f.x, time: t)
            f.vx += ((wind.breeze(at: t) + gust) * response(f) - f.vx) * ease
            f.x += f.vx * dt
            // Gusts hold flakes up a little, so they float before falling again.
            f.y -= f.speed * (1 - min(gust / 400, 0.25)) * dt
        }
        return points
    }
}

/// Shows a SnowField: one small layer per flake, each given its planned path
/// about once a second. macOS animates along it at the display's full rate, so
/// the app itself does nothing in between.
final class SnowView: NSView {
    static let image = makeFlakeImage(size: 48)
    private static let keyTimes: [NSNumber] = {
        // The two chunks meet at 0.5, listed twice so a recycled flake jumps.
        let half = (0...SnowField.steps).map { Double($0) / Double(SnowField.steps) / 2 }
        return (half + half.map { $0 + 0.5 }).map { NSNumber(value: $0) }
    }()
    private var layers: [Int: CALayer] = [:]
    let decorations = CALayer() // everything that isn't falling snow, behind it

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.backgroundColor = .clear
        decorations.frame = CGRect(origin: .zero, size: frame.size)
        decorations.zPosition = -1
        layer?.addSublayer(decorations)
    }
    required init?(coder: NSCoder) { fatalError() }

    func show(_ field: SnowField, fps: Float) {
        guard let root = layer else { return }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        var gone = layers
        for f in field.flakes {
            let l: CALayer
            if let have = layers[f.id] { l = have; gone[f.id] = nil } else {
                l = CALayer()
                l.contents = Self.image
                l.bounds = CGRect(x: 0, y: 0, width: f.size, height: f.size)
                if let t = f.fadeStart, CACurrentMediaTime() < t + 0.7 {
                    let fade = CABasicAnimation(keyPath: "opacity")
                    (fade.fromValue, fade.toValue) = (0, f.alpha)
                    (fade.beginTime, fade.duration, fade.fillMode) = (t, 0.7, .backwards)
                    l.add(fade, forKey: "fade")
                }
                root.addSublayer(l)
                layers[f.id] = l
            }
            l.opacity = f.hidden ? 0 : f.alpha
            // Current chunk plus the next: replacing it anywhere in the next
            // second is seamless, even if the app is briefly held up.
            let move = CAKeyframeAnimation(keyPath: "position")
            move.values = f.current + f.next
            move.keyTimes = Self.keyTimes
            move.beginTime = field.start
            move.duration = 2 * SnowField.chunk
            move.fillMode = .both
            move.isRemovedOnCompletion = false
            move.limit(to: fps)
            l.add(move, forKey: "move")
        }
        let melts = field.flakes.isEmpty // the snow was switched off
        for (id, l) in gone {
            layers[id] = nil
            guard melts else { l.removeFromSuperlayer(); continue }
            let fade = CABasicAnimation(keyPath: "opacity")
            (fade.fromValue, fade.toValue, fade.duration) = (l.opacity, 0, 0.7)
            l.opacity = 0
            l.add(fade, forKey: "fade")
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { l.removeFromSuperlayer() }
        }
        CATransaction.commit()
    }
}

final class SnowWindow: NSWindow {
    let snow: SnowView
    let displayID: CGDirectDisplayID
    init(screen: NSScreen) {
        snow = SnowView(frame: NSRect(origin: .zero, size: screen.frame.size))
        displayID = screen.displayID
        super.init(contentRect: screen.frame, styleMask: .borderless, backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        collectionBehavior = .desktopsOnly
        animationBehavior = .none
        contentView = snow
        setFrame(screen.frame, display: false)
    }
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

extension NSScreen {
    var displayID: CGDirectDisplayID {
        deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? CGDirectDisplayID ?? 0
    }
}

// MARK: - State

/// Everything on one screen besides the falling snow.
@MainActor
final class Decor {
    let size: CGSize
    var piles: Piles?, lights: Lights?, santa: Santa?, frost: Frost?, fireworks: Fireworks?
    init(size: CGSize) { self.size = size }

    /// Santa and fireworks go in front of everything. What rests on things goes
    /// in `rest`, under the Dock and the menus; so does frost, unless it stays
    /// behind the windows, in `back`.
    func install(in view: SnowView, back: SnowView?, rest: SnowView) {
        quietly {
            fireworks?.install(in: view.decorations)
            frost?.install(in: (back ?? rest).decorations)
            santa?.install(in: view.decorations)
            piles?.install(in: rest.decorations)
            lights?.install(in: rest.decorations)
        }
    }
}

@MainActor
final class SnowController: ObservableObject {
    private let defaults = UserDefaults.standard
    private var windows: [SnowWindow] = [] // the falling snow
    private var others: [SnowWindow] = [] // Santa and fireworks; settled snow, lights and frost
    private var fields: [CGDirectDisplayID: SnowField] = [:]
    private var decor: [CGDirectDisplayID: Decor] = [:]
    private var covered: Set<CGDirectDisplayID> = [] // screens showing a full-screen app: left clear
    private var entering: (screens: Set<CGDirectDisplayID>, until: CFTimeInterval) = ([], 0) // on their way there
    private var desktops: [CGDirectDisplayID: WallpaperSnow] = [:]
    private var trees: [CGDirectDisplayID: Tree] = [:]
    private var snowmen: [CGDirectDisplayID: Snowman] = [:]
    private var catchers: [CGDirectDisplayID: TouchCatcher] = [:] // on touch screens
    private let wind = Wind()
    private var timer: Timer?
    private var chase: Timer? // follows a window being dragged
    private var chaseUntil: CFTimeInterval = 0
    private var lastLook: CFTimeInterval = 0
    private var pointer: (at: CGPoint, time: CFTimeInterval)?, finger: (at: CGPoint, time: CFTimeInterval)?
    private var depth: CGFloat = 0 // how far the snow has deepened while nobody was here
    private var backAt: CFTimeInterval = 0, buryUntil: CFTimeInterval = 0
    private var leftAt: Date? // when the screen went to sleep or was locked
    private var monitors: [Any] = []
    private var activity: NSObjectProtocol?
    private lazy var power = PowerWatch { [weak self] in self?.rebuild() }

    @Published var isSnowing: Bool { didSet { defaults.set(isSnowing, forKey: "snowing"); rebuild() } }
    /// Falling flakes only: the lights, Santa and the rest carry on without them.
    @Published var hasSnowfall: Bool { didSet { defaults.set(hasSnowfall, forKey: "snowfall"); snowfallChanged() } }
    @Published var amount: Double { didSet { defaults.set(amount, forKey: "amount"); amountChanged() } }
    @Published var behindWindows: Bool { didSet { defaults.set(behindWindows, forKey: "behindWindows"); rebuild() } }
    @Published var savesBattery: Bool { didSet { defaults.set(savesBattery, forKey: "savesBattery"); rebuild() } }
    @Published var hasPiles: Bool { didSet { defaults.set(hasPiles, forKey: "piles"); rebuild() } }
    @Published var hasLights: Bool { didSet { defaults.set(hasLights, forKey: "lights"); rebuild() } }
    @Published var hasSanta: Bool { didSet { defaults.set(hasSanta, forKey: "santa"); rebuild() } }
    @Published var hasTree: Bool { didSet { defaults.set(hasTree, forKey: "tree"); rebuild() } }
    private var isTreeLit: Bool { didSet { defaults.set(isTreeLit, forKey: "treeLit"); trees.values.forEach { $0.isLit = isTreeLit } } }
    @Published var hasFireworks: Bool { didSet { defaults.set(hasFireworks, forKey: "fireworks"); rebuild() } }
    @Published var hasSounds: Bool { didSet { defaults.set(hasSounds, forKey: "sounds"); if !hasSounds { hush() }; chooseSpeaker() } }
    private func hush() { decor.values.forEach { $0.fireworks?.hush(); $0.santa?.hush() } }
    /// With several screens, only one of the sleighs makes a noise.
    private func chooseSpeaker() { for (i, d) in decor.values.enumerated() { d.santa?.isHeard = hasSounds && i == 0 } }
    @Published var hasFrost: Bool { didSet { defaults.set(hasFrost, forKey: "frost"); rebuild() } }
    @Published var hasWallpaperSnow: Bool { didSet { defaults.set(hasWallpaperSnow, forKey: "wallpaperSnow"); rebuild() } }
    private lazy var overlay = OverlaySpace()
    @Published var checksForUpdates: Bool { didSet { defaults.set(checksForUpdates, forKey: "updates"); if !checksForUpdates { newVersion = nil }; checkForUpdate() } }
    @Published private(set) var newVersion: String?
    @Published private(set) var updateNote: String? // what the menu says after Check for Updates
    /// System Settings › Accessibility › Reduce Motion.
    @Published private(set) var isStill = NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    @Published var opensAtLogin = SMAppService.mainApp.status == .enabled
    @Published var loginError: String?
    /// The menu's little scene only moves while someone can see it.
    @Published var isMenuOpen = false { didSet { if isMenuOpen { checkForUpdate() } else { updateNote = nil } } }

    init() {
        let d = UserDefaults.standard
        func flag(_ key: String) -> Bool { d.object(forKey: key) as? Bool ?? true }
        isSnowing = flag("snowing")
        hasSnowfall = flag("snowfall")
        amount = d.object(forKey: "amount") as? Double ?? 1.0
        behindWindows = d.bool(forKey: "behindWindows")
        savesBattery = flag("savesBattery")
        hasPiles = flag("piles")
        hasLights = flag("lights")
        hasSanta = flag("santa")
        hasTree = flag("tree")
        isTreeLit = d.bool(forKey: "treeLit")
        hasFrost = flag("frost")
        hasFireworks = flag("fireworks")
        hasSounds = flag("sounds")
        hasWallpaperSnow = flag("wallpaperSnow")
        checksForUpdates = flag("updates")
        updateNote = Updater.justUpdated().map { "Updated to \($0)" }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isStill != NSWorkspace.shared.accessibilityDisplayShouldReduceMotion else { return }
                self.isStill.toggle()
                self.snowfallChanged()
            }
        }
        NotificationCenter.default.addObserver(forName: NSApplication.didChangeScreenParametersNotification,
                                               object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.rebuild() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
                                                          object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.spaceChanged() }
        }
        // Wallpapers often change with light and dark mode: clear the old one at once.
        DistributedNotificationCenter.default().addObserver(forName: .init("AppleInterfaceThemeChangedNotification"), object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.desktops.values.forEach { $0.appearanceChanged() } }
        }
        FullScreen.watch { [weak self] in self?.makeWay($0) }
        FullScreen.watchOverview { [weak self] in
            guard let self, self.isRunning, self.hasPiles || self.hasLights else { return }
            self.lookAtWindows()
            self.follow(CACurrentMediaTime(), for: 0.8)
        }
        DispatchQueue.main.async { self.rebuild(); self.checkForUpdate() }
    }

    // MARK: Going easy

    private var isSaving: Bool { savesBattery && (power.isSaving || defaults.bool(forKey: "pretendBattery")) }
    /// Snow is slow, so 60 frames a second looks the same as 120 for less work.
    private var fps: Float { (defaults.object(forKey: "fps") as? Double).map(Float.init) ?? (isSaving ? 30 : 60) }
    private var liveAmount: Double { !hasSnowfall || isStill ? 0 : isSaving ? amount * 0.6 : amount }
    /// Off, or nobody can see the screen.
    private var isRunning: Bool { isSnowing && !power.isAway }

    /// Above the desktop icons and the tree, under every app window.
    private static let low = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 2)
    /// Above every window and the menu bar, so snow falls from the very top.
    private static let high = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 1)

    /// In front of windows, but under the Dock, the menu bar and whatever opens from them.
    private static let middle = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.dockWindow)) - 1)

    // MARK: Running

    private func showAll() {
        for w in windows { if let f = fields[w.displayID] { w.snow.show(f, fps: fps) } }
    }

    private func snowfallChanged() {
        guard isRunning, !hasSnowfall || isStill else { return rebuild() }
        for f in fields.values { f.amount = 0; f.clear() }
        showAll()
        desktops.values.forEach { $0.melt() }
        desktops = [:]
        if isStill { rebuild() }
    }

    private func amountChanged() {
        for f in fields.values { f.amount = liveAmount; f.topUp(fadeFrom: CACurrentMediaTime()) }
        for d in desktops.values { d.field.amount = liveAmount * 0.7; d.field.topUp(fadeFrom: CACurrentMediaTime()) }
        showAll()
    }

    /// Plans the next second of snow and looks after the decorations. Each
    /// plan reaches a second further than it needs to.
    private func tick() {
        let now = CACurrentMediaTime()
        if showingFullScreen() != covered { spaceChanged() } // macOS doesn't always say
        deepen(now)
        if lookAtWindows() { follow(now) }
        for w in windows {
            guard let f = fields[w.displayID] else { continue }
            if let d = decor[w.displayID] {
                let landed = f.collectLandings(until: now)
                if let piles = d.piles {
                    for l in landed { piles.deposit(on: l.window, x: l.x, flake: l.flake) }
                    if hasSnowfall {
                        if now < buryUntil { piles.bury() }
                        if now - backAt < 1 { piles.grow(0.02) } else if isStill { piles.grow(0.003, to: 0.7) }
                    }
                    piles.settle()
                }
                if !covered.contains(w.displayID) { d.santa?.tick(now); d.fireworks?.tick(now) }
                d.frost?.tick(now)
            }
            if f.advance(to: now) { w.snow.show(f, fps: fps) }
        }
        snowmen.values.forEach { $0.tick(now) }
        aimCatchers()
        // A finger leaves the pointer where it last touched, and nothing says it has gone.
        if now - (pointer?.time ?? 0) > 1.5 { for s in NSScreen.screens where s.hasTouch { decor[s.displayID]?.lights?.settle() } }
        if hasFireworks, !isStill, Fireworks.isMidnight() { lightFireworks() }
        desktops.values.forEach { $0.tick(now) }
    }

    /// The snow gets deeper while nobody is at the Mac, and slowly shrinks back
    /// once they are, so it's never in the way for long.
    private func deepen(_ now: CFTimeInterval) {
        if hasSnowfall, Self.idle > 180, !Self.isWatching {
            depth = min(1, depth + 0.5 / 600)
            backAt = now
        } else if depth > 0, now - backAt > 25 {
            depth = max(0, depth - 0.5 / 75)
        }
        decor.values.forEach { $0.piles?.depth = depth }
    }

    /// Seconds since anyone touched the keyboard, mouse or trackpad.
    private static var idle: Double { CGEventSource.secondsSinceLastEventType(.combinedSessionState, eventType: CGEventType(rawValue: ~0)!) }

    /// Something is keeping the screen awake: a film, a call or a presentation.
    private static var isWatching: Bool {
        var found: Unmanaged<CFDictionary>?
        guard IOPMCopyAssertionsStatus(&found) == kIOReturnSuccess, let all = found?.takeRetainedValue() as? [String: Int] else { return false }
        return (all[kIOPMAssertionTypePreventUserIdleDisplaySleep] ?? 0) > 0 || (all[kIOPMAssertionTypeNoDisplaySleep] ?? 0) > 0
    }

    /// Coming back to a screen that was asleep or locked: it kept snowing.
    private func welcomeBack() {
        guard let left = leftAt else { return }
        leftAt = nil
        let minutes = Date().timeIntervalSince(left) / 60
        guard hasSnowfall, minutes > 3 else { return }
        let now = CACurrentMediaTime()
        (depth, backAt, buryUntil) = (max(depth, CGFloat(min(1, max(0.35, minutes / 15)))), now, now + 3)
        SnowLog.write("back after \(Int(minutes)) min, depth \(String(format: "%.2f", depth))")
        if minutes > 10, Bool.random() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { MainActor.assumeIsolated { self.snowmen.values.forEach { $0.arrive() } } } }
    }

    private func checkForUpdate() {
        guard checksForUpdates else { return }
        newVersion = Updates.known
        Updates.check { [weak self] in if self?.checksForUpdates == true, case .newer(let v) = $0 { self?.newVersion = v } }
    }

    /// Asked for in the menu: checks right away, and always answers.
    func checkForUpdateNow() {
        guard updateNote != "Checking…" else { return }
        updateNote = "Checking…"
        Updates.check(now: true) { [weak self] in
            switch $0 {
            case .newer(let v): self?.newVersion = v; self?.updateNote = nil
            case .latest: self?.newVersion = nil; self?.updateNote = "\(Updates.current) is the latest"
            case .failed: self?.updateNote = "Couldn’t check"
            }
        }
    }

    /// Reads where windows are. True if any of them moved.
    @discardableResult
    private func lookAtWindows(spaceChanged: Bool = false) -> Bool {
        guard hasPiles || hasLights || hasFrost else { return false }
        let now = CACurrentMediaTime()
        lastLook = now
        var any = false
        for screen in NSScreen.screens {
            guard !covered.contains(screen.displayID), let d = decor[screen.displayID] else { continue }
            let desktop = Desktop.read(screen)
            d.frost?.banners = desktop.banners
            d.lights?.end = desktop.banners.map(\.minX).min()
            d.frost?.see(behindWindows ? [] : desktop.windows.map(\.rect)) // behind them, it needn't care
            d.lights?.isHidden = desktop.menuBar == 0 || desktop.isOverview // a full-screen app is in front, or the names of the Spaces
            guard let moved = d.piles?.update(desktop, now: now, spaceChanged: spaceChanged), !moved.isEmpty else { continue }
            any = true
            if let f = fields[screen.displayID], f.windowsMoved(moved) {
                windows.filter { $0.displayID == screen.displayID }.forEach { $0.snow.show(f, fps: fps) }
            }
        }
        return any
    }

    /// While a window is on the move, follow it closely; otherwise twice a
    /// second is plenty.
    private func chaseWindows() {
        let now = CACurrentMediaTime()
        guard hasPiles, isRunning, now - lastLook > 1 / 40 else { return }
        if lookAtWindows() { follow(now) }
    }

    private func follow(_ now: CFTimeInterval, for time: CFTimeInterval = 0.4) {
        chaseUntil = max(chaseUntil, now + time)
        guard chase == nil else { return }
        let t = Timer(timeInterval: 1 / 60, repeats: true) { [weak self] timer in
            MainActor.assumeIsolated {
                guard let self, CACurrentMediaTime() < self.chaseUntil else { timer.invalidate(); self?.chase = nil; return }
                if self.lookAtWindows() { self.chaseUntil = max(self.chaseUntil, CACurrentMediaTime() + 0.4) }
            }
        }
        RunLoop.main.add(t, forMode: .common)
        chase = t
    }

    /// A finger is on something that can be touched; see TouchCatcher.
    private func touched(_ id: CGDirectDisplayID, at p: CGPoint, _ phase: TouchCatcher.Phase) {
        guard !covered.contains(id), let d = decor[id] else { return }
        catchers[id]?.note(p, phase)
        let now = CACurrentMediaTime(), last = finger
        finger = phase == .ended ? nil : (p, now)
        pointer = nil // the trackpad's starts afresh
        switch phase {
        case .began: d.frost?.touch(at: p)
        case .moved:
            d.frost?.pointer(at: p, radius: Frost.finger)
            if let last { d.piles?.sweep(from: last.at, to: p, dt: now - last.time) }
        case .ended: d.frost?.lift()
        }
    }

    /// Tells the catchers where there's something to touch. What has just been
    /// wiped can still be rubbed for a moment.
    private func aimCatchers() {
        for c in catchers.values { c.settle() }
        for (id, c) in catchers where !c.isTouching && CACurrentMediaTime() - c.touchedAt > 4 {
            guard !covered.contains(id), let d = decor[id] else { c.areas = []; continue }
            c.areas = (d.frost?.ice ?? []) + (d.piles?.drifts ?? [])
        }
    }

    private func pointerMoved() {
        let p = NSEvent.mouseLocation, now = CACurrentMediaTime(), last = pointer
        pointer = (p, now)
        catchers.values.forEach { $0.pointer(at: CGPoint(x: p.x - $0.frame.minX, y: p.y - $0.frame.minY)) }
        for screen in NSScreen.screens {
            guard !covered.contains(screen.displayID), let d = decor[screen.displayID] else { continue }
            let local = CGPoint(x: p.x - screen.frame.minX, y: p.y - screen.frame.minY)
            d.lights?.pointer(at: local)
            d.frost?.pointer(at: local)
            if let last, now - last.time < 0.5 {
                d.piles?.sweep(from: CGPoint(x: last.at.x - screen.frame.minX, y: last.at.y - screen.frame.minY), to: local, dt: now - last.time)
            }
        }
    }

    private func start() {
        if timer == nil {
            // Keep macOS from napping the app while it's snowing.
            activity = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Animating snowfall")
            let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
            t.tolerance = 0.1
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
        monitors.forEach(NSEvent.removeMonitor)
        monitors = []
        func watch(_ mask: NSEvent.EventTypeMask, _ act: @escaping @MainActor () -> Void) {
            if let m = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: { _ in MainActor.assumeIsolated(act) }) { monitors.append(m) }
        }
        if hasLights || hasFrost || hasPiles { watch([.mouseMoved, .leftMouseDragged]) { [weak self] in self?.pointerMoved() } }
        if hasPiles {
            watch(.leftMouseDragged) { [weak self] in self?.chaseWindows() }
            // A click may have closed or raised a window.
            watch(.leftMouseUp) { [weak self] in
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) { MainActor.assumeIsolated { self?.chaseWindows() } }
            }
        }
    }

    private func stop() {
        timer?.invalidate(); timer = nil
        chase?.invalidate(); chase = nil
        monitors.forEach(NSEvent.removeMonitor); monitors = []
        if let activity { ProcessInfo.processInfo.endActivity(activity) }
        activity = nil
    }

    /// Fresh windows showing the current scene exactly where it is. Falling
    /// snow is in front of everything or, like the frost, stays on the desktop.
    /// All but that snow in front belongs to the desktops, so macOS slides it
    /// away with them when a full-screen app comes in.
    private func makeWindows() {
        (windows, others) = ([], [])
        for screen in NSScreen.screens {
            guard let field = fields[screen.displayID] else { continue }
            func window(_ level: NSWindow.Level) -> SnowWindow { let w = SnowWindow(screen: screen); w.level = level; return w }
            let snow = window(behindWindows ? Self.low : Self.high), rest = window(Self.middle), show = window(Self.high)
            decor[screen.displayID]?.install(in: show.snow, back: behindWindows ? snow.snow : nil, rest: rest.snow)
            snow.snow.show(field, fps: fps)
            // Snow in front lives in the overlay space, so it falls straight through Space switches.
            if !behindWindows, overlay != nil { snow.collectionBehavior = [.stationary, .fullScreenAuxiliary, .ignoresCycle] }
            for w in [rest, show, snow] { w.orderFrontRegardless() }
            if !behindWindows { overlay?.add(snow) }
            windows.append(snow)
            others += [rest, show]
        }
    }

    private func retire(_ old: [SnowWindow]) {
        old.forEach { overlay?.remove($0); $0.orderOut(nil) }
    }

    /// An app is about to go full screen: snow no longer lands on what's leaving.
    private func makeWay(_ screens: Set<CGDirectDisplayID>) {
        guard isRunning else { return }
        entering = (screens, CACurrentMediaTime() + 1.5)
        covered.formUnion(screens)
        fields.filter { screens.contains($0.key) }.values.forEach { $0.lift() }
        for w in windows where screens.contains(w.displayID) { if let f = fields[w.displayID] { w.snow.show(f, fps: fps) } }
        SnowLog.write("making way for full screen")
    }

    private func showingFullScreen() -> Set<CGDirectDisplayID> {
        let now = FullScreen.screens()
        return CACurrentMediaTime() < entering.until ? now.union(entering.screens) : now
    }

    /// Rebuilds after a setting, power or display change, keeping each
    /// screen's snowfall and decorations where it can.
    func rebuild() {
        let old = windows + others
        (windows, others) = ([], [])
        guard isRunning else {
            if isSnowing { if leftAt == nil { leftAt = Date(timeIntervalSinceNow: -Self.idle) } } else { (leftAt, depth) = (nil, 0) }
            stop()
            desktops.values.forEach { $0.close() }
            trees.values.forEach { $0.close() }
            snowmen.values.forEach { $0.close() }
            catchers.values.forEach { $0.close() }
            hush()
            (fields, decor, desktops, trees, snowmen, catchers) = ([:], [:], [:], [:], [:], [:])
            return retire(old)
        }
        welcomeBack()
        let screens = NSScreen.screens, ids = Set(screens.map(\.displayID))
        fields = fields.filter { ids.contains($0.key) }
        decor = decor.filter { ids.contains($0.key) }
        for (id, d) in desktops where !hasWallpaperSnow || !hasSnowfall || isSaving || isStill || d.frame != screens.first(where: { $0.displayID == id })?.frame { d.close(); desktops[id] = nil }
        for (id, t) in trees where !hasTree || !ids.contains(id) || t.frame != screens.first(where: { $0.displayID == id })?.frame { t.close(); trees[id] = nil }
        for (id, s) in snowmen where !hasTree || !ids.contains(id) || s.frame != screens.first(where: { $0.displayID == id })?.frame { s.close(); snowmen[id] = nil }
        let isTouchable = hasFrost || hasPiles
        for (id, c) in catchers where !isTouchable || c.frame != screens.first(where: { $0.displayID == id && $0.hasTouch })?.frame { c.close(); catchers[id] = nil }
        for screen in screens {
            let id = screen.displayID, size = screen.frame.size
            if isTouchable, screen.hasTouch, catchers[id] == nil {
                catchers[id] = TouchCatcher(screen: screen, touched: { [weak self] in self?.touched(id, at: $0, $1) }, pointed: { [weak self] in self?.pointerMoved() })
                catchers[id]?.goBehind(trees[id]?.number)
                catchers[id]?.goBehind(snowmen[id]?.number)
            }
            if hasTree {
                if trees[id] == nil {
                    let t = Tree(screen: screen, isLit: isTreeLit)
                    t.clicked = { [weak self] in self?.isTreeLit.toggle() }
                    t.missed = { [weak self, o = t.frame.origin] in self?.touched(id, at: CGPoint(x: $0.x - o.x, y: $0.y - o.y), $1) }
                    t.open()
                    trees[id] = t
                }
                trees[id]?.twinkles = !isSaving && !isStill
                if snowmen[id] == nil {
                    let s = Snowman(screen: screen)
                    s.missed = { [weak self, o = s.frame.origin] in self?.touched(id, at: CGPoint(x: $0.x - o.x, y: $0.y - o.y), $1) }
                    snowmen[id] = s
                }
                snowmen[id]?.isStill = isStill
            }
            if fields[id]?.size != size {
                fields[id] = SnowField(size: size, amount: liveAmount, wind: wind, now: CACurrentMediaTime())
                decor[id] = Decor(size: size)
                desktops[id]?.close(); desktops[id] = nil
            }
            guard let field = fields[id], let d = decor[id] else { continue }
            field.amount = liveAmount
            field.topUp(fadeFrom: CACurrentMediaTime())
            let bar = Desktop.read(screen).menuBar, barHeight = max(bar, screen.frame.maxY - screen.visibleFrame.maxY)
            d.piles = hasPiles ? d.piles ?? Piles(size: size) : nil
            d.lights = hasLights && barHeight > 0 ? d.lights ?? Lights(width: size.width, top: size.height - barHeight) : nil
            d.santa = hasSanta ? d.santa ?? Santa(size: size) : nil
            d.frost = hasFrost ? d.frost ?? Frost(size: size) : nil
            d.frost?.tree = hasTree ? Tree.place(on: size) : nil
            d.lights?.twinkles = !isSaving && !isStill
            d.santa?.fliesAlone = !isStill
            d.piles?.depth = depth
            d.piles?.fps = fps
            d.santa?.fps = fps
            d.fireworks = d.fireworks ?? Fireworks(size: size)
            d.fireworks?.fps = fps
            field.landing = hasPiles ? { [weak self, weak p = d.piles] a, b in
                MainActor.assumeIsolated { self?.covered.contains(id) == true ? nil : p?.landing(from: a, to: b) }
            } : nil
            if hasWallpaperSnow, hasSnowfall, !isSaving, !isStill {
                let w = desktops[id] ?? WallpaperSnow(screen: screen, amount: liveAmount * 0.7, wind: wind)
                w.field.amount = liveAmount * 0.7
                w.fps = fps
                desktops[id] = w
            }
        }
        chooseSpeaker()
        covered = showingFullScreen()
        lookAtWindows()
        makeWindows()
        start()
        retire(old)
    }

    func lightFireworks() {
        for (i, d) in decor.filter({ !covered.contains($0.key) }).values.enumerated() { d.fireworks?.light(withSound: hasSounds && i == 0) } // one screen's worth of noise
    }
    func sendSanta() { for (id, d) in decor where !covered.contains(id) { d.santa?.fly() } }

    /// macOS sometimes stops drawing the snow window after a Space switch (the
    /// flakes freeze mid-air), while new windows always draw. The scene itself
    /// lives outside the windows, so hand it to fresh ones: the swap is
    /// invisible and the snow simply keeps falling.
    private func spaceChanged() {
        guard isRunning else { return }
        let was = covered
        entering.screens.subtract(FullScreen.screens()) // arrived
        covered = showingFullScreen()
        fields.filter { covered.subtracting(was).contains($0.key) }.values.forEach { $0.lift() }
        lookAtWindows(spaceChanged: true)
        let old = windows + others
        makeWindows()
        desktops.values.forEach { $0.spaceChanged() }
        trees.values.forEach { $0.open() }
        snowmen.values.forEach { $0.refresh() }
        SnowLog.write("space changed\(covered.isEmpty ? "" : ", full screen")")
        DispatchQueue.main.async { [weak self] in self?.retire(old) }
    }

    func setOpensAtLogin(_ on: Bool) {
        loginError = nil
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
        } catch {
            loginError = "Add it in System Settings › General › Login Items instead."
        }
        opensAtLogin = SMAppService.mainApp.status == .enabled
    }

    var amountLabel: String {
        guard hasSnowfall else { return "No snow falling" }
        if isStill { return "Settling quietly, for Reduce Motion" }
        switch amount {
        case ..<0.6: return "Flurries"
        case ..<1.3: return "Gentle"
        case ..<2.2: return "Steady"
        default: return "Blizzard"
        }
    }
}

// MARK: - App

@main
struct DesktopSnowApp: App {
    @NSApplicationDelegateAdaptor(StatusBarController.self) private var bar

    // The app lives in the menu bar; there is no window to show.
    var body: some Scene { Settings { EmptyView() } }
}

/// The menu bar icon: a click turns everything on or off, a right-click (or
/// Control-click) opens the options panel.
@MainActor
final class StatusBarController: NSObject, NSApplicationDelegate, NSPopoverDelegate {
    private var snow: SnowController!
    private var item: NSStatusItem!
    private let popover = NSPopover()
    private var watch: AnyCancellable?
    private var panel: PanelController!

    func applicationDidFinishLaunching(_ notification: Notification) {
        snow = SnowController()
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = item.button {
            button.target = self
            button.action = #selector(clicked(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.toolTip = "Desktop Snow: click to turn everything on or off, right-click for options"
        }
        panel = PanelController(snow: snow, popover: popover)
        popover.contentViewController = panel
        popover.behavior = .transient
        popover.delegate = self
        popover.animates = true
        watch = snow.$isSnowing.sink { [weak self] on in self?.showIcon(snowing: on) }
    }

    func popoverWillShow(_ notification: Notification) { snow.isMenuOpen = true }
    func popoverDidClose(_ notification: Notification) { snow.isMenuOpen = false }

    private func showIcon(snowing: Bool) {
        let image = NSImage(systemSymbolName: snowing ? "snowflake" : "snowflake.slash",
                            accessibilityDescription: snowing ? "Desktop Snow on" : "Desktop Snow off")
        image?.isTemplate = true
        item.button?.image = image
    }

    @objc private func clicked(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let wantsOptions = event?.type == .rightMouseUp || event?.modifierFlags.contains(.control) == true
        if wantsOptions {
            if popover.isShown {
                popover.performClose(nil)
            } else {
                popover.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
                NSApp.activate()
                popover.contentViewController?.view.window?.makeKey()
            }
        } else {
            if popover.isShown { popover.performClose(nil) }
            snow.isSnowing.toggle()
        }
    }
}
