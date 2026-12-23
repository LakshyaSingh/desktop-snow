import AppKit

/// A half-minute firework show: at midnight as the New Year begins, or
/// whenever it's asked for. The screen dims a little so the sparks glow.
@MainActor
final class Fireworks {
    private struct Shell { let at: CFTimeInterval; let from: CGPoint; let to: CGPoint; let kind: Int; let color: Int; let size: CGFloat; let rise: Double; let seed: UInt64 }
    private static let length: CFTimeInterval = 26
    private static let colors: [(CGFloat, CGFloat, CGFloat)] = [(1, 0.24, 0.26), (1, 0.72, 0.22), (0.28, 0.92, 0.46), (0.34, 0.62, 1), (0.82, 0.42, 1), (1, 0.93, 0.82), (1, 0.42, 0.72)]
    private static let sparks = colors.map(spark)
    private static let streaks = colors.map(streak)

    private let size: CGSize
    private var root = CALayer()
    private var started: CFTimeInterval?
    private var shells: [Shell] = []
    private var lit = 0 // shells already on screen
    private var heard = 0 // shells whose sound is already under way
    private var boom: Boom?
    var fps: Float = 60

    init(size: CGSize) { self.size = size }

    /// True for the first few minutes of 1 January, once a year.
    static func isMidnight(_ now: Date = Date(), _ defaults: UserDefaults = .standard) -> Bool {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day, .hour, .minute], from: now)
        guard c.month == 1, c.day == 1, c.hour == 0, let m = c.minute, m < 5, let y = c.year, defaults.integer(forKey: "fireworksYear") != y else { return false }
        defaults.set(y, forKey: "fireworksYear")
        return true
    }

    func install(in parent: CALayer) {
        root = CALayer()
        parent.addSublayer(root)
        build()
    }

    func hush() { boom?.stop(); boom = nil }

    func tick(_ now: CFTimeInterval) {
        guard let s = started else { return }
        if now > s + Self.length + 5 { started = nil; return quietly { root.sublayers = nil } }
        quietly { lightUpcoming(now) }
    }

    /// Shells are made just before they fly and cleared once burnt out.
    private func lightUpcoming(_ now: CFTimeInterval) {
        guard let started else { return }
        while lit < shells.count, started + shells[lit].at < now + 1.3 {
            if started + shells[lit].at + shells[lit].rise + 3 > now { launch(shells[lit], started + shells[lit].at) }
            if lit >= heard { // not again when the windows are swapped
                let s = shells[lit]
                boom?.burst(at: started + s.at + s.rise, across: s.to.x / size.width, size: s.size, crackles: s.kind == 3)
                heard = lit + 1
            }
            lit += 1
        }
        root.sublayers?.filter { ($0.value(forKey: "ends") as? Double).map { $0 < now } ?? false }.forEach { $0.removeFromSuperlayer() }
    }

    func light(withSound: Bool) {
        guard started == nil else { return }
        boom = withSound ? Boom() : nil
        heard = 0
        started = CACurrentMediaTime() + 0.2
        shells = []
        var t = 0.0
        while t < Self.length - 3 {
            let finale = t > Self.length - 9
            for _ in 0..<(finale ? 2 : Int.random(in: 1...2)) {
                let x = size.width * .random(in: 0.12...0.88)
                shells.append(Shell(at: t + .random(in: 0...0.35), from: CGPoint(x: x + .random(in: -90...90), y: -10),
                                    to: CGPoint(x: x, y: size.height * .random(in: 0.50...0.86)), kind: finale && Bool.random() ? 2 : .random(in: 0...3),
                                    color: [0, 2, 3, 4, 5, 6, 0, 3].randomElement()!, size: .random(in: 0.75...1.25), rise: .random(in: 1.0...1.35), seed: .random(in: 1...UInt64.max)))
            }
            t += finale ? .random(in: 0.35...0.6) : .random(in: 0.7...1.25)
        }
        shells.sort { $0.at < $1.at }
        quietly { build() }
    }

    private func build() {
        root.sublayers = nil
        lit = 0
        let now = CACurrentMediaTime()
        guard let started, now < started + Self.length + 4 else { return }
        let night = CALayer()
        night.frame = CGRect(origin: .zero, size: size)
        night.backgroundColor = CGColor(red: 0.01, green: 0.015, blue: 0.05, alpha: 1)
        night.opacity = 0
        let dusk = CAKeyframeAnimation(keyPath: "opacity")
        (dusk.values, dusk.keyTimes) = ([0, 0.5, 0.5, 0], [0, 0.05, 0.92, 1])
        (dusk.beginTime, dusk.duration) = (started, Self.length + 3)
        dusk.limit(to: 30)
        night.add(dusk, forKey: "dusk")
        root.addSublayer(night)
        lightUpcoming(now)
    }

    private func launch(_ s: Shell, _ t: CFTimeInterval) {
        // The rocket, slowing as it climbs, shedding embers.
        let climb = CAKeyframeAnimation(keyPath: "emitterPosition")
        climb.values = (0...16).map { k -> CGPoint in
            let u = CGFloat(k) / 16, e = 1 - (1 - u) * (1 - u)
            return CGPoint(x: s.from.x + (s.to.x - s.from.x) * u, y: s.from.y + (s.to.y - s.from.y) * e)
        }
        let rocket = emitter([cell(Self.sparks[1], rate: 230, life: 0.7, speed: 15, scale: 0.26, fall: -60, fade: -1.4)], at: t, for: s.rise)
        (climb.beginTime, climb.duration) = (t, s.rise)
        climb.limit(to: fps)
        rocket.add(climb, forKey: "climb")

        // The burst: a quick flash, then stars thrown out in a sphere.
        let boom = t + s.rise
        let flash = CALayer()
        flash.contents = Self.sparks[s.kind == 2 ? 1 : s.color]
        flash.bounds = CGRect(x: 0, y: 0, width: 620 * s.size, height: 620 * s.size)
        flash.position = s.to
        flash.opacity = 0
        let pop = CAKeyframeAnimation(keyPath: "opacity")
        (pop.values, pop.keyTimes) = ([0, 0.8, 0.22, 0], [0, 0.1, 0.4, 1])
        (pop.beginTime, pop.duration) = (boom, 0.5)
        pop.limit(to: fps)
        flash.add(pop, forKey: "pop")

        let burst = CALayer()
        burst.frame = CGRect(origin: .zero, size: size)
        burst.setValue(boom + 3.8, forKey: "ends")
        burst.addSublayer(flash)
        root.addSublayer(burst)
        var rng = Seeded(state: s.seed)
        switch s.kind {
        case 0: // peony, with a contrasting heart
            stars(190, s, boom, color: s.color, speed: 880, life: 1.9, tail: 0.085, width: 10, in: burst, &rng)
            stars(70, s, boom, color: (s.color + 3) % 7, speed: 400, life: 1.6, tail: 0.08, width: 10, in: burst, &rng)
        case 1: // chrysanthemum: long glowing tails
            stars(170, s, boom, color: s.color, speed: 920, life: 2.1, tail: 0.27, width: 8, in: burst, &rng)
        case 2: // golden willow, drooping towards the ground
            stars(170, s, boom, color: 1, speed: 760, life: 3.1, tail: 0.55, width: 6.5, droop: 1.15, in: burst, &rng)
        default: // tails that end in crackling silver
            stars(140, s, boom, color: s.color, speed: 860, life: 1.7, tail: 0.17, width: 8, in: burst, &rng)
            stars(100, s, boom, color: 5, speed: 800, life: 2.5, tail: 0.02, width: 11, crackles: true, in: burst, &rng)
        }
    }

    /// Stars from one shell. Each slows in the air and falls, and its tail is
    /// as long as it is fast.
    private func stars(_ n: Int, _ s: Shell, _ t: CFTimeInterval, color: Int, speed: CGFloat, life: Double, tail: CGFloat, width: CGFloat,
                       droop: CGFloat = 1, crackles: Bool = false, in parent: CALayer, _ rng: inout Seeded) {
        let drag: CGFloat = 2.6, g: CGFloat = 105 * droop, count = 18
        for _ in 0..<n {
            // Even over a sphere, seen flat: most appear near the rim.
            let z = CGFloat.random(in: -1...1, using: &rng), a = CGFloat.random(in: 0...(2 * .pi), using: &rng), flat = sqrt(1 - z * z)
            let v = speed * s.size * .random(in: 0.92...1.05, using: &rng), (dx, dy) = (cos(a) * flat, sin(a) * flat)
            let lasts = life * .random(in: 0.8...1.08, using: &rng)
            var points: [CGPoint] = [], widths: [CGFloat] = [], angles: [CGFloat] = [], times: [NSNumber] = []
            for k in 0...count {
                let u = pow(Double(k) / Double(count), 1.7), q = CGFloat(u * lasts), e = exp(-drag * q) // most samples where it moves fastest
                let far = v / drag * (1 - e), (vx, vy) = (dx * v * e, dy * v * e - g / drag * (1 - e) * 2.2)
                points.append(CGPoint(x: s.to.x + dx * far, y: s.to.y + dy * far - g * (q / drag - (1 - e) / (drag * drag)) * 2.2))
                widths.append(max(width, min(hypot(vx, vy) * tail, far + width)))
                let angle = atan2(vy, vx), last = angles.last ?? angle
                angles.append(last + atan2(sin(angle - last), cos(angle - last))) // never the long way round
                times.append(NSNumber(value: u))
            }
            let l = CALayer()
            l.anchorPoint = CGPoint(x: 1, y: 0.5) // the head leads
            l.bounds = CGRect(x: 0, y: 0, width: width, height: width)
            l.contents = Self.streaks[color]
            l.opacity = 0
            func add(_ key: String, _ values: [Any], _ at: [NSNumber]) {
                let anim = CAKeyframeAnimation(keyPath: key)
                (anim.values, anim.keyTimes, anim.beginTime, anim.duration) = (values, at, t, lasts)
                anim.limit(to: fps)
                l.add(anim, forKey: key)
            }
            add("position", points, times)
            add("bounds.size.width", widths, times)
            add("transform.rotation.z", angles, times)
            if crackles { // unseen at first, then sparkling out
                let start = Double.random(in: 0.45...0.6, using: &rng), steps = 14
                add("opacity", [0, 0] + (0..<steps).map { $0 % 2 == 0 ? Double.random(in: 0.6...1, using: &rng) : 0 } + [0],
                    [0, NSNumber(value: start)] + (0..<steps).map { NSNumber(value: start + (1 - start) * (Double($0) + 0.5) / Double(steps + 1)) } + [1])
            } else {
                add("opacity", [1, 1, 0.75, 0], [0, 0.45, 0.72, 1])
            }
            parent.addSublayer(l)
        }
    }

    private static func streak(_ c: (CGFloat, CGFloat, CGFloat)) -> CGImage? {
        drawImage(width: 96, height: 16, scale: 1) { ctx in // a soft tail running up to a white-hot head
            for x in 0..<96 {
                let u = CGFloat(x) / 95, body = pow(u, 1.15), hot = pow(max(0, (u - 0.72) / 0.28), 2), end = min(1, (1 - u) / 0.05)
                for y in 0..<16 {
                    let d = abs(CGFloat(y) - 7.5) / 8, across = pow(max(0, 1 - d), 1.6), a = min(1, body * across * 1.7) * max(0.3, end)
                    let w = min(1, hot * across * 1.1 + 0.15 * across * u)
                    ctx.setFillColor(CGColor(red: c.0 + (1 - c.0) * w, green: c.1 + (1 - c.1) * w, blue: c.2 + (1 - c.2) * w, alpha: a))
                    ctx.fill(CGRect(x: x, y: y, width: 1, height: 1))
                }
            }
        }
    }

    private func emitter(_ cells: [CAEmitterCell], at t: CFTimeInterval, for length: Double) -> CAEmitterLayer {
        let e = CAEmitterLayer()
        e.frame = CGRect(origin: .zero, size: size)
        e.emitterShape = .point
        e.renderMode = .additive
        e.emitterCells = cells
        e.birthRate = 0
        let on = CABasicAnimation(keyPath: "birthRate")
        (on.fromValue, on.toValue, on.beginTime, on.duration) = (1, 1, t, length)
        on.limit(to: fps)
        e.add(on, forKey: "on")
        e.setValue(t + length + 1.5, forKey: "ends")
        root.addSublayer(e)
        return e
    }

    private func cell(_ image: CGImage?, rate: Float, life: Float, speed: CGFloat, spread: CGFloat = 0.6, scale: CGFloat, fall: CGFloat, fade: Float) -> CAEmitterCell {
        let c = CAEmitterCell()
        c.contents = image
        (c.birthRate, c.lifetime, c.lifetimeRange) = (rate, life, life * 0.25)
        (c.velocity, c.velocityRange, c.emissionRange) = (speed, speed * spread, 2 * .pi)
        (c.scale, c.scaleRange, c.scaleSpeed) = (scale, scale * 0.35, -scale * 0.28 / CGFloat(life))
        (c.yAcceleration, c.alphaSpeed, c.alphaRange) = (fall, fade, 0.2)
        return c
    }

    private static func spark(_ c: (CGFloat, CGFloat, CGFloat)) -> CGImage? {
        drawImage(width: 32, height: 32, scale: 1) { ctx in
            let colors = [CGColor(red: 1, green: 1, blue: 1, alpha: 1), CGColor(red: c.0, green: c.1, blue: c.2, alpha: 0.85), CGColor(red: c.0, green: c.1, blue: c.2, alpha: 0.18), CGColor(red: c.0, green: c.1, blue: c.2, alpha: 0)]
            let g = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray, locations: [0.05, 0.24, 0.5, 1])!
            ctx.drawRadialGradient(g, startCenter: CGPoint(x: 16, y: 16), startRadius: 0, endCenter: CGPoint(x: 16, y: 16), endRadius: 16, options: [])
        }
    }
}
