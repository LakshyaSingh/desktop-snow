import AppKit

extension NSScreen {
    var hasTouch: Bool { if #available(macOS 27.0, *) { touchCapabilities.contains(.multiTouch) } else { false } }
}

/// Lets a finger reach the frost, lights and settled snow. macOS gives a touch
/// only to the window under it, as a click and drag, so this one lies on the
/// desktop, beneath every app, and catches those that land on something to
/// play with. A trackpad's pointer is left to click whatever is there: the
/// window steps aside while it's near.
@MainActor
final class TouchCatcher {
    enum Phase { case began, moved, ended }

    let frame: CGRect // of the screen
    private let window: NSPanel, view: CatchView
    private(set) var touchedAt: CFTimeInterval = -.infinity
    private(set) var isTouching = false
    private var isAside = false, pointedAt: CFTimeInterval = 0

    /// `touched` is told where on this screen the finger is.
    init(screen: NSScreen, touched: @escaping (CGPoint, Phase) -> Void, pointed: @escaping () -> Void) {
        frame = screen.frame
        view = CatchView(frame: CGRect(origin: .zero, size: frame.size))
        window = NSPanel(contentRect: frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        // Clear parts of a window let clicks through, but only while
        // ignoresMouseEvents has never been set: even false catches them all.
        window.isOpaque = false
        window.backgroundColor = .clear
        window.hasShadow = false
        window.hidesOnDeactivate = false
        window.isReleasedWhenClosed = false
        window.animationBehavior = .none
        window.collectionBehavior = .desktopsOnly
        window.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) + 1)
        window.contentView = view
        window.setFrame(frame, display: false)
        view.touched = { [weak self] p, phase in
            guard let self else { return }
            (self.isTouching, self.touchedAt) = (phase != .ended, CACurrentMediaTime())
            touched(p, phase)
        }
        view.pointed = pointed
        window.orderFrontRegardless()
    }

    /// The tree and the snowman take their own touches, so they stay in front.
    func goBehind(_ number: Int?) { if let number { window.order(.below, relativeTo: number) } }

    /// Where there's something to touch.
    var areas: [CGRect] = [] { didSet { if areas != oldValue { reshape() } } }

    /// A mouse or trackpad moved its pointer here; fingers don't have one.
    func pointer(at p: CGPoint) {
        let aside = areas.contains { $0.insetBy(dx: -24, dy: -24).contains(p) }
        pointedAt = CACurrentMediaTime()
        if !isTouching, aside != isAside { isAside = aside; reshape() }
    }

    /// Back again once the pointer has been left alone for a while.
    func settle() { if isAside, CACurrentMediaTime() - pointedAt > 8 { isAside = false; reshape() } }

    private func reshape() {
        let path = CGMutablePath()
        if !isAside { areas.forEach { path.addRect($0) } }
        quietly { view.shape.path = path }
    }

    func close() { window.orderOut(nil) }
    var number: Int { window.windowNumber }
}

private final class CatchView: NSView {
    let shape = CAShapeLayer()
    var touched: (CGPoint, TouchCatcher.Phase) -> Void = { _, _ in }
    var pointed: () -> Void = {}

    override init(frame: CGRect) {
        super.init(frame: frame)
        wantsLayer = true
        shape.fillColor = CGColor(gray: 0, alpha: 0.01) // too faint to see, enough to be touched
        layer?.addSublayer(shape)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .activeAlways, .inVisibleRect], owner: self))
        setAccessibilityElement(false)
    }
    required init?(coder: NSCoder) { fatalError() }

    private func at(_ e: NSEvent) -> CGPoint { convert(e.locationInWindow, from: nil) }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override func mouseDown(with event: NSEvent) { touched(at(event), .began) }
    override func mouseDragged(with event: NSEvent) { touched(at(event), .moved) }
    override func mouseUp(with event: NSEvent) { touched(at(event), .ended) }
    override func mouseMoved(with event: NSEvent) { pointed() }
}
