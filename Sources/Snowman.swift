import AppKit

/// A snowman who turns up on the desktop now and then, usually while you're
/// away, stands about for a while and melts. The art is made in art/blender/snowman.py.
@MainActor
final class Snowman {
    private static let height: CGFloat = 210
    private static let picture = asset("snowman"), mound = asset("snowman-mound")

    private let screen: NSScreen
    let frame: CGRect // of the screen
    var missed: (NSPoint, TouchCatcher.Phase) -> Void = { _, _ in }
    private var window: NSPanel?
    private var body = CALayer() // him and the mound he stands on
    private var man = CALayer()
    private var next: CFTimeInterval
    private var leaves: CFTimeInterval = 0
    var isStill = false // for Reduce Motion

    init(screen: NSScreen) {
        (self.screen, frame) = (screen, screen.frame)
        next = CACurrentMediaTime() + .random(in: 900...2100)
    }

    /// Beside the tree, or in the other corner if a wide Dock is in the way.
    static func place(on s: CGSize, dock: CGRect?) -> CGRect {
        guard let picture else { return .zero }
        let w = height * CGFloat(picture.width) / CGFloat(picture.height), tree = Tree.place(on: s)
        let r = CGRect(x: tree.minX - w + 26, y: 2, width: w, height: height)
        return dock.map { $0.maxX > r.minX + 12 } == true ? CGRect(x: 26, y: 2, width: w, height: height) : r
    }

    func tick(_ now: CFTimeInterval) {
        if window != nil, now > leaves { melt() } else if window == nil, now > next { arrive() }
    }

    func arrive() {
        guard window == nil else { return }
        leaves = CACurrentMediaTime() + .random(in: 1200...2400)
        open()
        guard !isStill else { return fade(0, 1, 0.6) }
        // Comes up out of the snow, and settles.
        let rise = CASpringAnimation(keyPath: "transform.scale.y")
        (rise.fromValue, rise.toValue, rise.damping, rise.stiffness, rise.mass) = (0.05, 1, 13, 90, 1)
        rise.duration = rise.settlingDuration
        body.add(rise, forKey: "rise")
        fade(0, 1, 0.35)
    }

    private func fade(_ a: Float, _ b: Float, _ time: Double) {
        let f = CABasicAnimation(keyPath: "opacity")
        (f.fromValue, f.toValue, f.duration) = (a, b, time)
        quietly { body.opacity = b }
        body.add(f, forKey: "fade")
    }

    private func melt() {
        next = CACurrentMediaTime() + .random(in: 1800...4200)
        let time = isStill ? 0.8 : 6.0
        if !isStill {
            let sink = CABasicAnimation(keyPath: "transform")
            sink.toValue = CATransform3DMakeScale(1.12, 0.25, 1)
            (sink.duration, sink.fillMode, sink.isRemovedOnCompletion) = (time, .forwards, false)
            sink.timingFunction = CAMediaTimingFunction(name: .easeIn)
            sink.limit(to: 30)
            body.add(sink, forKey: "sink")
        }
        let f = CABasicAnimation(keyPath: "opacity")
        (f.fromValue, f.toValue, f.beginTime, f.duration, f.fillMode, f.isRemovedOnCompletion) = (1, 0, CACurrentMediaTime() + time * 0.6, time * 0.4, .forwards, false)
        body.add(f, forKey: "fade")
        let w = window
        window = nil
        DispatchQueue.main.asyncAfter(deadline: .now() + time) { w?.orderOut(nil) }
    }

    /// Clicked: a hop and a wobble. The mound stays where it is.
    private func hop() {
        guard !isStill, man.animation(forKey: "hop") == nil else { return }
        let up = CAKeyframeAnimation(keyPath: "transform.translation.y")
        (up.values, up.keyTimes) = ([0, 0, 26, 0, 7, 0], [0, 0.14, 0.38, 0.62, 0.78, 0.92])
        up.timingFunctions = [.linear, .easeOut, .easeIn, .easeOut, .easeIn].map { CAMediaTimingFunction(name: $0) }
        let squash = CAKeyframeAnimation(keyPath: "transform.scale.y")
        (squash.values, squash.keyTimes) = ([1, 0.92, 1.04, 1, 0.94, 1], [0, 0.14, 0.32, 0.6, 0.68, 1])
        let sway = CAKeyframeAnimation(keyPath: "transform.rotation.z")
        (sway.values, sway.keyTimes) = ([0, 0.05, -0.04, 0.02, 0], [0, 0.38, 0.66, 0.84, 1])
        let all = CAAnimationGroup()
        (all.animations, all.duration) = ([up, squash, sway], 0.9)
        man.add(all, forKey: "hop")
    }

    /// Puts him in a fresh window; see SnowController.spaceChanged.
    func refresh() { if window != nil { open() } }

    private func open() {
        guard let picture = Self.picture else { SnowLog.write("snowman: picture missing"); return }
        let old = window, place = Self.place(on: frame.size, dock: Desktop.read(screen).dock)
        let room = CGRect(x: place.minX - 24, y: 0, width: place.width + 48, height: place.maxY + 40) // to hop in
        let w = NSPanel(contentRect: room.offsetBy(dx: frame.minX, dy: frame.minY), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.hidesOnDeactivate = false
        w.isReleasedWhenClosed = false
        w.animationBehavior = .none
        w.collectionBehavior = .desktopsOnly
        w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        let art = CGRect(x: 24, y: place.minY, width: place.width, height: place.height)
        let view = FigureView(frame: CGRect(origin: .zero, size: room.size), outline: picture, art: art, label: "Snowman")
        view.clicked = { [weak self] in self?.hop() }
        view.missed = { [weak self] in self?.missed($0, $1) }
        view.wantsLayer = true
        quietly {
            body = CALayer()
            body.anchorPoint = CGPoint(x: 0.5, y: 0)
            body.frame = art
            man = CALayer()
            man.anchorPoint = CGPoint(x: 0.5, y: 0.035) // his feet
            let ground = CALayer()
            for (l, image) in [(ground, Self.mound), (man, picture)] {
                (l.contents, l.frame, l.contentsGravity, l.minificationFilter) = (image, body.bounds, .resizeAspect, .trilinear)
                body.addSublayer(l)
            }
            view.layer?.addSublayer(body)
        }
        w.contentView = view
        w.setFrame(room.offsetBy(dx: frame.minX, dy: frame.minY), display: false)
        w.orderFrontRegardless()
        window = w
        if let old { DispatchQueue.main.async { old.orderOut(nil) } }
    }

    func close() { window?.orderOut(nil); window = nil }
    var number: Int? { window?.windowNumber }
}
