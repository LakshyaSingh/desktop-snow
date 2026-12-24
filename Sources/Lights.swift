import AppKit

/// A string of bulbs hanging under the menu bar. Each bulb twinkles on its own
/// endless loop, so nothing here wakes the app; near the pointer or a finger they swing
/// out of the way.
@MainActor
final class Lights {
    private struct Bulb { let x: CGFloat; let y: CGFloat; let color: Int; let period: Double; let phase: Double }
    private static let colors: [(CGFloat, CGFloat, CGFloat)] = [(0.95, 0.20, 0.24), (1.0, 0.74, 0.22), (0.20, 0.76, 0.38), (0.27, 0.56, 1.0), (1.0, 0.48, 0.16)]
    private static let bulbs = colors.map { bulbImage($0) }
    private static let glows = colors.map { glowImage($0) }
    private static let reach: CGFloat = 70

    private let width: CGFloat, top: CGFloat
    private var plan: [Bulb] = []
    private var layers: [CALayer] = []
    private var pushed: Set<Int> = []
    private var root = CALayer()
    private var cord = CAShapeLayer()
    /// Where a notification begins; the string stops short of it.
    var end: CGFloat? { didSet { if end != oldValue { shorten() } } }
    var twinkles = true // steady when saving battery
    var isHidden = false { didSet { if isHidden != oldValue { root.opacity = isHidden ? 0 : 1 } } } // fades

    init(width: CGFloat, top: CGFloat) {
        (self.width, self.top) = (width, top)
        var n = 0
        for x in stride(from: CGFloat(20), to: width - 10, by: 38) {
            plan.append(Bulb(x: x, y: wire(x), color: n % Self.colors.count, period: .random(in: 1.4...3.2), phase: .random(in: 0...6)))
            n += 1
        }
    }

    /// The wire's height at `x`: a row of shallow swags.
    private func wire(_ x: CGFloat) -> CGFloat {
        let swag = width / (width / 190).rounded(), u = x.truncatingRemainder(dividingBy: swag) / swag
        return top - 3 - 4 * 13 * u * (1 - u)
    }

    func install(in parent: CALayer) {
        root = CALayer()
        root.opacity = isHidden ? 0 : 1
        root.allowsGroupOpacity = false
        layers = []
        pushed = []
        cord = CAShapeLayer()
        let path = CGMutablePath()
        path.move(to: CGPoint(x: 0, y: wire(0)))
        for x in stride(from: CGFloat(5), through: width + 5, by: 5) { path.addLine(to: CGPoint(x: x, y: wire(min(x, width)))) }
        cord.path = path
        cord.fillColor = nil
        cord.strokeColor = CGColor(red: 0.10, green: 0.24, blue: 0.15, alpha: 0.95)
        cord.lineWidth = 1.6
        root.addSublayer(cord)
        for b in plan {
            let l = CALayer() // hangs from its cap, so it can swing
            l.anchorPoint = CGPoint(x: 0.5, y: 1)
            l.bounds = CGRect(x: 0, y: 0, width: 12, height: 20)
            l.position = CGPoint(x: b.x, y: b.y + 2)
            l.contents = Self.bulbs[b.color]
            let glow = CALayer()
            glow.frame = CGRect(x: 6 - 22, y: 8 - 22, width: 44, height: 44)
            glow.contents = Self.glows[b.color]
            glow.opacity = 0.9
            let twinkle = CABasicAnimation(keyPath: "opacity")
            (twinkle.fromValue, twinkle.toValue) = (0.25, 1)
            twinkle.duration = b.period
            twinkle.autoreverses = true
            twinkle.repeatCount = .infinity
            twinkle.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
            twinkle.beginTime = 1 - b.phase // fixed, so new windows pick up in step
            twinkle.limit(to: 15)
            if twinkles { glow.add(twinkle, forKey: "twinkle") } else { glow.opacity = 0.7 }
            l.addSublayer(glow)
            root.addSublayer(l)
            layers.append(l)
        }
        parent.addSublayer(root)
        if end != nil { shorten() }
    }

    private func shorten() {
        cord.strokeEnd = min(1, (end ?? width + 5) / (width + 5)) // fades and draws back by itself
        for (b, l) in zip(plan, layers) { l.opacity = b.x > (end ?? .infinity) - 14 ? 0 : 1 }
    }

    /// Where the bulbs hang.
    var area: CGRect? { isHidden ? nil : CGRect(x: 0, y: top - 38, width: min(width, end ?? width), height: 38) }

    /// The finger lifted: they swing back.
    func lift() { pointer(at: CGPoint(x: 0, y: -1000)) }

    func pointer(at p: CGPoint) {
        guard !layers.isEmpty else { return }
        let near = p.y > top - 60 && p.y <= top + 6 && !isHidden
        guard near || !pushed.isEmpty else { return }
        CATransaction.begin()
        CATransaction.setAnimationDuration(near ? 0.18 : 0.6)
        CATransaction.setAnimationTimingFunction(near ? CAMediaTimingFunction(name: .easeOut) : CAMediaTimingFunction(controlPoints: 0.3, 1.6, 0.5, 1))
        for (i, b) in plan.enumerated() {
            let d = b.x - p.x, close = near && abs(d) < Self.reach
            guard close || pushed.contains(i) else { continue }
            let side: CGFloat = d < 0 ? -1 : 1, push = close ? 1 - abs(d) / Self.reach : 0
            layers[i].transform = CATransform3DRotate(CATransform3DMakeTranslation(side * push * 14, 0, 0), side * push * 1.15, 0, 0, 1)
            if close { pushed.insert(i) } else { pushed.remove(i) }
        }
        CATransaction.commit()
    }

    private static func bulbImage(_ c: (CGFloat, CGFloat, CGFloat)) -> CGImage? {
        drawImage(width: 12, height: 20, scale: 3) { ctx in
            ctx.setFillColor(CGColor(red: 0.13, green: 0.30, blue: 0.19, alpha: 1))
            ctx.addPath(CGPath(roundedRect: CGRect(x: 3.6, y: 14, width: 4.8, height: 5), cornerWidth: 1.2, cornerHeight: 1.2, transform: nil)); ctx.fillPath()
            let body = CGMutablePath()
            body.move(to: CGPoint(x: 6, y: 0.8))
            body.addCurve(to: CGPoint(x: 4, y: 14.4), control1: CGPoint(x: -0.6, y: 5.4), control2: CGPoint(x: 1.6, y: 12.6))
            body.addLine(to: CGPoint(x: 8, y: 14.4))
            body.addCurve(to: CGPoint(x: 6, y: 0.8), control1: CGPoint(x: 10.4, y: 12.6), control2: CGPoint(x: 12.6, y: 5.4))
            ctx.saveGState(); ctx.addPath(body); ctx.clip()
            let light = CGColor(red: min(1, c.0 + 0.3), green: min(1, c.1 + 0.3), blue: min(1, c.2 + 0.3), alpha: 1)
            let dark = CGColor(red: c.0 * 0.78, green: c.1 * 0.78, blue: c.2 * 0.78, alpha: 1)
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [light, CGColor(red: c.0, green: c.1, blue: c.2, alpha: 1), dark] as CFArray, locations: [0, 0.45, 1])!
            ctx.drawRadialGradient(g, startCenter: CGPoint(x: 5, y: 9), startRadius: 0, endCenter: CGPoint(x: 6, y: 7), endRadius: 9, options: .drawsAfterEndLocation)
            ctx.restoreGState()
            ctx.setFillColor(CGColor(gray: 1, alpha: 0.6)); ctx.fillEllipse(in: CGRect(x: 3.6, y: 7.4, width: 1.8, height: 4.2))
        }
    }

    private static func glowImage(_ c: (CGFloat, CGFloat, CGFloat)) -> CGImage? {
        drawImage(width: 44, height: 44, scale: 1.5) { ctx in
            let colors = [0.75, 0.28, 0].map { CGColor(red: min(1, c.0 + 0.12), green: min(1, c.1 + 0.12), blue: min(1, c.2 + 0.12), alpha: $0) }
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0, 0.35, 1])!
            ctx.drawRadialGradient(g, startCenter: CGPoint(x: 22, y: 22), startRadius: 0, endCenter: CGPoint(x: 22, y: 22), endRadius: 22, options: [])
        }
    }
}

func drawImage(width: CGFloat, height: CGFloat, scale: CGFloat, _ draw: (CGContext) -> Void) -> CGImage? {
    guard let ctx = CGContext(data: nil, width: Int(width * scale), height: Int(height * scale), bitsPerComponent: 8, bytesPerRow: 0,
                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
    ctx.scaleBy(x: scale, y: scale)
    draw(ctx)
    return ctx.makeImage()
}
