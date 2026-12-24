import AppKit

/// A Christmas tree standing in the bottom-right corner of the desktop, behind
/// every app window: beside the Dock its foot peeks out, and on the desktop all
/// of it shows. A click switches its lights on or off.
@MainActor
final class Tree {
    private static let height: CGFloat = 340
    private static let off = asset("tree-off"), lit = (0..<3).compactMap { asset("tree-lit-\($0)") }

    static var outline: CGImage? { off }
    /// Where it stands on a screen of this size.
    static func place(on screen: CGSize) -> CGRect {
        guard let off else { return .zero }
        let width = height * CGFloat(off.width) / CGFloat(off.height)
        return CGRect(x: screen.width - width - 10, y: 0, width: width, height: height)
    }

    private let screen: NSScreen
    let frame: CGRect // of the screen
    private var window: NSPanel?
    private var lights = CALayer()
    var clicked: () -> Void = {}, missed: (NSPoint, TouchCatcher.Phase) -> Void = { _, _ in }
    var isLit: Bool { didSet { if isLit != oldValue { switchLights() } } }
    var twinkles = true { didSet { if twinkles != oldValue { twinkle() } } } // steady when saving battery

    init(screen: NSScreen, isLit: Bool) { (self.screen, frame, self.isLit) = (screen, screen.frame, isLit) }

    /// Puts the tree up in a fresh window; see SnowController.spaceChanged.
    func open() {
        guard let off = Self.off else { return }
        let old = window, place = Self.place(on: frame.size).offsetBy(dx: frame.minX, dy: frame.minY), size = place.size
        let w = NSPanel(contentRect: place, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        w.isOpaque = false
        w.backgroundColor = .clear
        w.hasShadow = false
        w.hidesOnDeactivate = false
        w.isReleasedWhenClosed = false
        w.animationBehavior = .none
        w.collectionBehavior = .desktopsOnly
        w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        let view = FigureView(frame: CGRect(origin: .zero, size: size), outline: off, art: CGRect(origin: .zero, size: size), label: "Christmas tree")
        view.clicked = { [weak self] in self?.clicked() }
        view.missed = { [weak self] in self?.missed($0, $1) }
        view.wantsLayer = true
        let whole = view.bounds
        quietly {
            func layer(_ image: CGImage) -> CALayer {
                let l = CALayer()
                (l.contents, l.frame, l.contentsGravity, l.minificationFilter) = (image, whole, .resizeAspect, .trilinear)
                return l
            }
            view.layer?.addSublayer(layer(off))
            lights = CALayer()
            lights.frame = view.bounds
            lights.opacity = isLit ? 1 : 0
            Self.lit.forEach { lights.addSublayer(layer($0)) }
            view.layer?.addSublayer(lights)
            twinkle()
        }
        w.contentView = view
        w.setFrame(place, display: false)
        w.orderFrontRegardless()
        window = w
        if let old { DispatchQueue.main.async { old.orderOut(nil) } }
    }

    func close() { window?.orderOut(nil); window = nil }

    /// The strings catch with a flicker, and go out in one soft fade.
    private func switchLights() {
        let a = CAKeyframeAnimation(keyPath: "opacity")
        a.values = isLit ? [0, 0.7, 0.35, 1] : [1, 0]
        a.duration = isLit ? 0.7 : 0.35
        quietly { lights.opacity = isLit ? 1 : 0 }
        lights.add(a, forKey: "switch")
        twinkle()
    }

    /// Each picture has a different third of the bulbs at their brightest;
    /// fading between them needs nothing from the app once it has started.
    private func twinkle() {
        for (i, l) in (lights.sublayers ?? []).enumerated() where i > 0 {
            l.removeAnimation(forKey: "twinkle")
            quietly { l.opacity = i == 1 ? 0.5 : 0.33 }
            guard isLit, twinkles else { continue }
            let a = CABasicAnimation(keyPath: "opacity")
            (a.fromValue, a.toValue) = (0, 1)
            (a.duration, a.autoreverses, a.repeatCount) = (i == 1 ? 1.7 : 2.6, true, .infinity)
            a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            a.limit(to: 20) // slow fades look the same
            l.add(a, forKey: "twinkle")
        }
    }

    var number: Int? { window?.windowNumber }
}

/// Takes clicks on the figure itself. macOS gives it those on the empty corners
/// round it too, so they're passed on to whatever ice lies there.
final class FigureView: NSView {
    var clicked: () -> Void = {}
    /// Where on the screen a click or finger that missed the figure is.
    var missed: (NSPoint, TouchCatcher.Phase) -> Void = { _, _ in }
    private var isMissing = false
    private let outline: NSBitmapImageRep, art: CGRect

    /// `art` is where in the view the picture is.
    init(frame: CGRect, outline: CGImage, art: CGRect, label: String) {
        self.art = art
        self.outline = NSBitmapImageRep(cgImage: outline)
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
        setAccessibilityLabel(label)
    }
    required init?(coder: NSCoder) { fatalError() }

    func isOn(_ p: CGPoint) -> Bool {
        let k = CGFloat(outline.pixelsWide) / art.width
        guard art.contains(p) else { return false }
        let c = outline.colorAt(x: Int((p.x - art.minX) * k), y: Int((art.maxY - p.y) * k))
        return (c?.alphaComponent ?? 0) > 0.2
    }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) {
        isMissing = !isOn(convert(event.locationInWindow, from: nil))
        if isMissing { miss(event, .began) } else { clicked() }
    }
    override func mouseDragged(with event: NSEvent) { if isMissing { miss(event, .moved) } }
    override func mouseUp(with event: NSEvent) { if isMissing { miss(event, .ended) } }
    private func miss(_ e: NSEvent, _ phase: TouchCatcher.Phase) { if let window { missed(window.convertPoint(toScreen: e.locationInWindow), phase) } }
    override func accessibilityPerformPress() -> Bool { clicked(); return true }
}
