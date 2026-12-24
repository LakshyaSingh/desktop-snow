import AppKit

func asset(_ name: String) -> CGImage? {
    let folder = ProcessInfo.processInfo.environment["SNOW_ASSETS"].map { URL(fileURLWithPath: $0) } ?? Bundle.main.resourceURL
    guard let url = folder?.appendingPathComponent(name + ".png"), let src = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
    return CGImageSourceCreateImageAtIndex(src, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) // decoded now, not mid-flight
}

/// Santa's sleigh and four reindeer, crossing the sky now and then and often
/// on Christmas Eve. The art is rendered from the 3D models in art/.
@MainActor
final class Santa {
    private static let flight: CFTimeInterval = 19
    private static let unit: CGFloat = 88 // points per metre in the models
    private static let stride = 0.64 // seconds per gallop
    private static let pairs = 2

    private let size: CGSize
    private var root = CALayer()
    private var started: CFTimeInterval?
    private var path: [CGPoint] = []
    private var next: CFTimeInterval
    private var gallop: [CGImage] = [] // only held while he's flying
    private var sleigh: CGImage?
    private var sound: Boom?
    var fliesAlone = true // not when macOS is asked for less motion: then only when sent
    var isHeard = false // on one screen only, and only with sounds on
    var fps: Float = 60

    init(size: CGSize) {
        self.size = size
        next = CACurrentMediaTime() + .random(in: 45...120)
    }

    static func isChristmasEve(_ date: Date = Date()) -> Bool {
        let c = Calendar(identifier: .gregorian).dateComponents([.month, .day], from: date)
        return c.month == 12 && c.day == 24
    }

    func install(in parent: CALayer) {
        root = CALayer()
        parent.addSublayer(root)
        build()
    }

    func tick(_ now: CFTimeInterval) {
        if let s = started, now > s + Self.flight + 2 {
            started = nil
            quietly { root.sublayers = nil }
            (gallop, sleigh, sound) = ([], nil, nil)
        }
        if now >= next, fliesAlone { fly() }
    }

    func fly() {
        guard started == nil else { return }
        let now = CACurrentMediaTime()
        next = now + (Self.isChristmasEve() ? .random(in: 240...480) : .random(in: 900...1800))
        gallop = (0..<20).compactMap { asset(String(format: "deer-%02d", $0)) }
        sleigh = asset("sleigh-00")
        guard gallop.count == 20, sleigh != nil else { SnowLog.write("santa: pictures missing"); return }
        started = now + 0.15
        // Right to left, climbing a little and settling again.
        let rise = size.height * .random(in: 0.07...0.12)
        let clear = size.height - 80 - 2.75 * Self.unit // his hat stays below the menu bar and the lights
        let y0 = min(size.height * .random(in: 0.56...0.68), clear - rise - 6)
        path = (0...80).map { k in
            let u = CGFloat(k) / 80
            return CGPoint(x: size.width + 560 - u * (size.width + 740), y: y0 + sin(u * .pi) * rise + sin(u * 11) * 6)
        }
        quietly { build() }
        if isHeard { sound = Boom(); sound?.sleigh(from: now + 0.15) }
    }

    func hush() { sound?.stop(); sound = nil }

    /// Where a point in the models' space falls on screen, seen from the same
    /// angle they were rendered at. +x is forwards, which is left on screen.
    private static func project(_ x: CGFloat, _ y: CGFloat, _ z: CGFloat) -> CGPoint {
        let yaw: CGFloat = 0.60, pitch: CGFloat = 0.13
        var d = (-sin(yaw), -sin(pitch), cos(yaw)); let l = sqrt(d.0 * d.0 + d.1 * d.1 + d.2 * d.2); d = (d.0 / l, d.1 / l, d.2 / l)
        let n = sqrt(d.2 * d.2 + d.0 * d.0), r = (-d.2 / n, CGFloat(0), d.0 / n)
        let u = (r.1 * d.2 - r.2 * d.1, r.2 * d.0 - r.0 * d.2, r.0 * d.1 - r.1 * d.0)
        return CGPoint(x: (r.0 * x + r.2 * z) * unit, y: (u.0 * x + u.1 * y + u.2 * z) * unit)
    }

    private func build() {
        root.sublayers = nil
        guard let started, let sleigh, CACurrentMediaTime() < started + Self.flight else { return }

        // Gold dust hangs in the sky behind the runners.
        let dust = CAEmitterLayer()
        dust.frame = CGRect(origin: .zero, size: size)
        dust.emitterShape = .line
        dust.emitterSize = CGSize(width: 90, height: 1)
        dust.renderMode = .additive
        dust.emitterCells = [(46, 0.22, 2.4, 1.0), (9, 0.5, 1.5, 0.8)].map { rate, scale, life, alpha in
            let c = CAEmitterCell()
            c.contents = Self.spark
            c.birthRate = Float(rate)
            c.lifetime = Float(life); c.lifetimeRange = 0.8
            c.velocity = 12; c.velocityRange = 14
            c.emissionRange = 2 * .pi
            c.yAcceleration = -13
            c.scale = scale; c.scaleRange = scale * 0.6; c.scaleSpeed = -scale * 0.35
            c.color = CGColor(red: 1, green: 0.9, blue: 0.7, alpha: alpha)
            c.alphaRange = 0.3; c.alphaSpeed = -0.42
            return c
        }
        dust.birthRate = 0
        let on = CABasicAnimation(keyPath: "birthRate")
        (on.fromValue, on.toValue) = (1, 1)
        time(on, started)
        dust.add(on, forKey: "on")
        dust.add(follow("emitterPosition", started, offset: Self.project(-0.55, 0.12, 0)), forKey: "follow")
        root.addSublayer(dust)

        let team = CALayer()
        team.position = CGPoint(x: -2000, y: 0)
        team.add(follow("position", started, offset: .zero), forKey: "follow")
        let spacing: CGFloat = 2.15, first: CGFloat = 3.0, lift: CGFloat = 0.12, half: CGFloat = 0.44
        func at(_ pair: Int) -> CGFloat { first + CGFloat(pair) * spacing }

        // Far row, then the lines between the rows, then the near row.
        for row in [half, -half] {
            for i in 0..<Self.pairs {
                let deer = CALayer()
                deer.bounds = CGRect(x: 0, y: 0, width: 2.72 * Self.unit, height: 2.72 * Self.unit)
                deer.position = Self.project(at(i) + 0.17 + (row > 0 ? 0.10 : 0), lift + 1.36, row)
                deer.contents = gallop[0]
                let run = CAKeyframeAnimation(keyPath: "contents")
                run.values = gallop
                run.calculationMode = .discrete
                run.duration = Self.stride
                run.repeatCount = .infinity
                let phase = Double((i * 7 + (row > 0 ? 3 : 0)) % 10) / 10 * Self.stride * 0.55 // not quite in step
                run.beginTime = started - 5 - phase
                run.limit(to: 30)
                deer.add(run, forKey: "run")
                bob(deer, by: 5, period: Self.stride, phase: phase, started)
                team.addSublayer(deer)
            }
            // Reins: from Santa's hands, through the ring on each back, to the collar of the leader.
            let rein = CGMutablePath()
            var last = Self.project(0.37, 1.46, row > 0 ? 0.23 : -0.23)
            rein.move(to: last)
            for i in 0..<Self.pairs {
                let ring = Self.project(at(i) + 0.09, lift + 1.33, row)
                rein.addQuadCurve(to: ring, control: CGPoint(x: (last.x + ring.x) / 2, y: min(last.y, ring.y) - 9))
                last = ring
            }
            rein.addLine(to: Self.project(at(Self.pairs - 1) + 0.27, lift + 1.35, row))
            team.addSublayer(line(rein, CGColor(red: 0.47, green: 0.03, blue: 0.05, alpha: 1), 1.7))
            if row > 0 {
                let pull = CGMutablePath()
                pull.move(to: Self.project(1.02, 0.36, 0))
                pull.addQuadCurve(to: Self.project(at(0) - 0.6, lift + 1.02, 0), control: Self.project(1.7, 0.45, 0))
                pull.addLine(to: Self.project(at(Self.pairs - 1), lift + 1.03, 0))
                team.addSublayer(line(pull, CGColor(red: 0.42, green: 0.05, blue: 0.05, alpha: 1), 2))
            }
        }
        let ride = CALayer()
        ride.bounds = CGRect(x: 0, y: 0, width: 3 * Self.unit, height: 3 * Self.unit * CGFloat(sleigh.height) / CGFloat(sleigh.width))
        ride.position = Self.project(-0.17, 1.27, 0)
        ride.contents = sleigh
        bob(ride, by: 3, period: 2.1, phase: 0.4, started)
        let tilt = CABasicAnimation(keyPath: "transform.rotation.z")
        (tilt.fromValue, tilt.toValue) = (-0.022, 0.022)
        loop(tilt, 1.7, started)
        ride.add(tilt, forKey: "tilt")
        team.addSublayer(ride)
        root.addSublayer(team)
    }

    private func line(_ path: CGPath, _ color: CGColor, _ width: CGFloat) -> CAShapeLayer {
        let l = CAShapeLayer()
        (l.path, l.fillColor, l.strokeColor, l.lineWidth, l.lineCap) = (path, nil, color, width, .round)
        return l
    }

    private func time(_ a: CAAnimation, _ start: CFTimeInterval) {
        a.beginTime = start
        a.duration = Self.flight
        a.limit(to: fps)
    }

    private func follow(_ key: String, _ start: CFTimeInterval, offset: CGPoint) -> CAAnimation {
        let a = CAKeyframeAnimation(keyPath: key)
        a.values = path.map { CGPoint(x: $0.x + offset.x, y: $0.y + offset.y) }
        time(a, start)
        return a
    }

    private func bob(_ l: CALayer, by h: CGFloat, period: Double, phase: Double, _ start: CFTimeInterval) {
        let a = CABasicAnimation(keyPath: "transform.translation.y")
        (a.fromValue, a.toValue) = (-h / 2, h / 2)
        loop(a, period / 2, start - phase)
        l.add(a, forKey: "bob")
    }

    private func loop(_ a: CABasicAnimation, _ half: Double, _ start: CFTimeInterval) {
        a.duration = half
        a.autoreverses = true
        a.repeatCount = .infinity
        a.timingFunction = CAMediaTimingFunction(name: .easeInEaseOut)
        a.beginTime = start - 5
        a.limit(to: fps)
    }

    static let spark = drawImage(width: 24, height: 24, scale: 1) { ctx in
        let c = [CGColor(red: 1, green: 1, blue: 1, alpha: 1), CGColor(red: 1, green: 0.84, blue: 0.45, alpha: 0.75), CGColor(red: 1, green: 0.7, blue: 0.25, alpha: 0)]
        let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: c as CFArray, locations: [0, 0.22, 1])!
        ctx.drawRadialGradient(g, startCenter: CGPoint(x: 12, y: 12), startRadius: 0, endCenter: CGPoint(x: 12, y: 12), endRadius: 12, options: [])
    }
}
