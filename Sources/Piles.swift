import AppKit

/// Snow lying along the tops of windows and the Dock. Flakes land and build it
/// up; the pointer sweeps it off, moving a window quickly shakes it off, and
/// closing one drops the lot onto whatever is below. While nobody is at the Mac
/// it deepens, and drifts gather along the foot of the screen.
@MainActor
final class Piles {
    nonisolated private static let cell: CGFloat = 6
    private static let dock = -1, ground = -2 // windows' own numbers are above zero

    private struct Pile {
        var box: CGRect
        var heights: [CGFloat]
        var open: [Bool] // not covered by a window in front
        var room: CGFloat
        var radius: CGFloat = 0 // of its top corners
        var movedAt: CFTimeInterval = 0
        var isStale = true // needs drawing
        func x(_ i: Int) -> CGFloat { box.minX + (CGFloat(i) + 0.5) * Piles.cell }
        func index(_ x: CGFloat) -> Int { Int(((x - box.minX) / Piles.cell).rounded(.down)) }
        /// How far the surface has curved away `x` along it.
        func dip(_ x: CGFloat) -> CGFloat {
            let e = min(x, box.width - x)
            guard e < radius else { return 0 }
            let k = radius - max(0, e)
            return radius - sqrt(max(0, radius * radius - k * k))
        }
    }

    private let size: CGSize
    private var piles: [Int: Pile] = [:]
    private var order: [Int] = []
    private var banners: [CGRect] = []
    private var resting: [Int: Pile] = [:] // windows on other Spaces keep their snow
    private var layers: [Int: PileLayer] = [:]
    private var root = CALayer()
    private var falling = 0
    private var loose: CGFloat = 0 // swept up but not yet enough for a lump
    private var calmUntil: CFTimeInterval = 0 // windows are flying back from Mission Control
    var fps: Float = 60
    /// From 0, a dusting, to 1, buried.
    var depth: CGFloat = 0

    init(size: CGSize) { self.size = size }

    func install(in parent: CALayer) {
        root = CALayer()
        root.opacity = isHidden ? 0 : 1
        root.allowsGroupOpacity = false
        parent.addSublayer(root)
        layers = [:]
        quietly { for id in piles.keys { piles[id]!.isStale = true; draw(id) } }
    }

    /// Mission Control shrinks the windows but not the snow, so it steps out of sight.
    private var isHidden = false {
        didSet {
            guard isHidden != oldValue else { return }
            CATransaction.begin()
            CATransaction.setAnimationDuration(isHidden ? 0.06 : 0.16) // gone before the windows get going
            root.opacity = isHidden ? 0 : 1
            CATransaction.commit()
        }
    }
    private var flying: [Int: CGRect] = [:] // where windows were at the last look, while it's hidden

    // MARK: Where it lies

    /// Takes in the latest window positions. Returns the windows that moved.
    @discardableResult
    func update(_ desktop: Desktop, now: CFTimeInterval, spaceChanged: Bool = false) -> Set<Int> {
        if isHidden || desktop.isOverview {
            let last = flying
            flying = Dictionary(desktop.windows.map { ($0.id, $0.rect) }, uniquingKeysWith: { a, _ in a })
            if desktop.isOverview { isHidden = true; calmUntil = now + 0.9; return [] }
            // Back as soon as the windows have all but landed.
            let still = flying.filter { id, r in last[id].map { hypot($0.minX - r.minX, $0.maxY - r.maxY) > 3 } ?? false }
            if now < calmUntil, !still.isEmpty { return Set(still.keys) }
        }
        var moved: Set<Int> = []
        var knocked: [(pile: Pile, id: Int, share: CGFloat, velocity: CGVector)] = []
        // A window that fills the screen has no gap above it, so its snow lies in
        // the empty strip along the foot of the menu bar, below the menus' names.
        let strip = desktop.menuBar > 0 ? max(0, min(10, (desktop.menuBar - 14) / 2)) : 0
        let ceiling = size.height - desktop.menuBar
        var surfaces = desktop.windows
        if let r = desktop.dock { surfaces.insert(WindowBox(id: Self.dock, rect: r), at: 0) } // it's in front of them all
        if depth > 0 { surfaces.append(WindowBox(id: Self.ground, rect: CGRect(x: 0, y: -100, width: size.width, height: 100))) }
        let seen = Set(surfaces.map(\.id))
        for (id, p) in piles where !seen.contains(id) {
            if spaceChanged, id > 0 { resting[id] = p } else if id != Self.ground { knocked.append((p, id, 1, .zero)) }
            piles[id] = nil
            layers.removeValue(forKey: id)?.removeFromSuperlayer()
            moved.insert(id)
        }
        order = surfaces.map(\.id)
        for w in surfaces {
            let count = max(1, Int(w.rect.width / Self.cell))
            var p = piles[w.id] ?? resting.removeValue(forKey: w.id)
                ?? Pile(box: w.rect, heights: Array(repeating: 0, count: count), open: Array(repeating: false, count: count), room: 0, movedAt: now)
            let old = piles[w.id]?.box, was = p
            p.box = w.rect
            if p.heights.count != count { // resized: snow stays where it was on screen, and what overhangs falls
                let shift = Int(((w.rect.minX - was.box.minX) / Self.cell).rounded()), n = was.heights.count
                p.heights = (0..<count).map { was.heights.indices.contains($0 + shift) ? was.heights[$0 + shift] : 0 }
                p.open = (0..<count).map { was.open.indices.contains($0 + shift) && was.open[$0 + shift] }
                var cut = was
                for i in max(0, shift)..<max(max(0, shift), min(n, count + shift)) { cut.heights[i] = 0 }
                if w.id > 0 { knocked.append((cut, w.id, 1, .zero)) }
                p.isStale = true
            }
            switch w.id {
            case Self.dock:
                p.radius = min(26, w.rect.height / 2)
                p.room = 13 + 23 * depth
            case Self.ground:
                p.room = 64 * depth
            default:
                p.room = max(0, min(20 + 28 * depth, max(ceiling - w.rect.maxY - 2, min(strip, ceiling + strip - w.rect.maxY))))
            }
            if p.room < 4 { p.room = 0 }
            if p.room != was.room { p.isStale = true }
            if let old, old != w.rect {
                moved.insert(w.id)
                let dt = CGFloat(min(max(now - p.movedAt, 1 / 120), 0.5))
                let v = CGVector(dx: (w.rect.minX - old.minX) / dt, dy: (w.rect.maxY - old.maxY) / dt), speed = hypot(v.dx, v.dy)
                if speed > 350, w.id > 0, now > calmUntil { knocked.append((p, w.id, min(0.22, (speed - 350) / 9000), v)) }
            }
            p.movedAt = now
            piles[w.id] = p
        }
        uncover(desktop)
        isHidden = false
        quietly {
            for k in knocked { shed(k.pile, k.id, share: k.share, velocity: k.velocity) } // now that what's below is known
            piles.keys.forEach(draw)
        }
        return moved
    }

    private func uncover(_ desktop: Desktop) {
        banners = desktop.banners
        for (depth, id) in order.enumerated() {
            guard let p = piles[id] else { continue }
            let y = p.box.maxY + 2
            let front = (order[..<depth].compactMap { piles[$0]?.box } + banners).filter { $0.minY <= y && $0.maxY >= y }
            let open = p.heights.indices.map { i in
                let x = p.x(i)
                return x > 0 && x < size.width && !front.contains { x >= $0.minX && x <= $0.maxX }
            }
            if open != p.open { piles[id]!.open = open; piles[id]!.isStale = true }
        }
    }

    /// The surface a flake or lump going from `a` to `b` comes down on, if any.
    private func catcher(_ a: CGPoint, _ b: CGPoint, except: Int? = nil) -> (id: Int, point: CGPoint)? {
        guard b.y < a.y else { return nil }
        for id in order where id != except {
            guard let p = piles[id], p.room > 0, a.y > p.box.maxY, b.y < p.box.maxY + p.room else { continue }
            let i = p.index(b.x)
            guard i > 1, i < p.heights.count - 2, p.open[i], limit(p, id, i) > 1 else { continue }
            let top = p.box.maxY + p.heights[i]
            if a.y >= top, b.y <= top { return (id, CGPoint(x: b.x, y: top)) }
        }
        return nil
    }

    /// Where a flake falling from `a` to `b` comes to rest, if it does.
    func landing(from a: CGPoint, to b: CGPoint) -> (window: Int, point: CGPoint)? {
        catcher(a, b).map { ($0.id, $0.point) }
    }

    // MARK: Building up

    func deposit(on id: Int, x: CGFloat, flake: CGFloat) {
        guard var p = piles[id], p.room > 0 else { return }
        let mid = p.index(x)
        for i in mid - 2...mid + 2 where p.heights.indices.contains(i) {
            let fall: CGFloat = [1, 0.7, 0.3][abs(i - mid)]
            p.heights[i] += flake * 0.045 * fall * max(0, 1 - p.heights[i] / p.room) // slows as it deepens
        }
        p.isStale = true
        piles[id] = p
    }

    /// Snow that arrives without being seen to fall: while nobody is watching,
    /// or when the Mac is set to show less motion.
    func grow(_ rate: CGFloat, to share: CGFloat = 1) {
        for id in piles.keys {
            guard var p = piles[id], p.room > 0 else { continue }
            for i in p.heights.indices where p.open[i] {
                p.heights[i] += max(0, limit(p, id, i) * share - p.heights[i]) * rate
            }
            p.isStale = true
            piles[id] = p
        }
    }

    /// As if it had been snowing all along: fills whatever is still bare.
    func bury() {
        for id in piles.keys {
            guard var p = piles[id], p.room > 0, (p.heights.max() ?? 0) < p.room * 0.4 else { continue }
            for i in p.heights.indices where p.open[i] { p.heights[i] = limit(p, id, i) * 0.94 }
            p.isStale = true
            piles[id] = p
        }
        quietly { piles.keys.forEach(draw) }
    }

    /// The deepest snow can lie at one spot: rounded off towards the ends, and
    /// uneven once it is deep, the way the wind leaves it.
    private func limit(_ p: Pile, _ id: Int, _ i: Int) -> CGFloat {
        let n = p.heights.count, x = p.x(i)
        let u = (x - (id == Self.ground ? 0 : p.box.minX)) / 100 + CGFloat(abs(id) % 97)
        let bumps = 0.5 + 0.28 * sin(u * 1.9) + 0.22 * sin(u * 4.3 + 1.7)
        let deep = p.room * (1 - (0.2 + 0.22 * depth) * bumps)
        if id == Self.ground { // slopes down to the Dock on either side
            guard let d = piles[Self.dock]?.box else { return deep }
            let gap = max(d.minX - x, x - d.maxX)
            return max(0, min(deep, (gap - 4) * 0.55))
        }
        let end = CGFloat(min(i, n - 1 - i)) - p.radius * 0.3 / Self.cell
        let k = max(0, min(1, end * 1.35 / max(deep, 1))) // a rounded shoulder at each end
        return deep * k * (2 - k)
    }

    /// Lets steep snow slump, then redraws. Called twice a second.
    func settle() {
        for id in piles.keys {
            guard var p = piles[id], p.heights.count > 4 else { continue }
            let n = p.heights.count, was = p.heights
            for i in 0..<n - 1 {
                let d = p.heights[i] - p.heights[i + 1]
                if abs(d) > 1.2 { p.heights[i] -= d * 0.2; p.heights[i + 1] += d * 0.2 }
            }
            for i in 0..<n { p.heights[i] = max(0, min(p.heights[i], limit(p, id, i))) }
            if zip(was, p.heights).contains(where: { abs($0 - $1) > 0.02 }) { p.isStale = true }
            piles[id] = p
        }
        quietly { piles.keys.forEach(draw) }
    }

    // MARK: Sweeping

    /// Where there's enough snow to sweep, with room for a fingertip.
    var drifts: [CGRect] {
        isHidden ? [] : order.compactMap { id in
            guard let p = piles[id], p.room > 0, let top = p.heights.max(), top > 2 else { return nil }
            return CGRect(x: p.box.minX, y: p.box.maxY - 2, width: p.box.width, height: max(26, top + 14))
        }
    }

    /// The pointer went from `a` to `b` in `dt` seconds. It pushes a little of
    /// the snow it touches ahead of it, and the rest crumbles off the edge.
    func sweep(from a: CGPoint, to b: CGPoint, dt: CFTimeInterval) {
        guard !isHidden else { return }
        for id in order {
            guard let p = piles[id], p.room > 0, let top = p.heights.max(), top > 0.6 else { continue }
            let low = p.box.maxY - 3, high = p.box.maxY + top + 7
            var reach: ClosedRange<CGFloat>?
            if let hit = Self.crossing(a, b, low, high) { reach = hit.lowerBound - 11...hit.upperBound + 11 }
            guard let reach, reach.upperBound > p.box.minX, reach.lowerBound < p.box.maxX else { continue }
            brush(id, reach, velocity: CGVector(dx: (b.x - a.x) / CGFloat(max(dt, 1 / 120)), dy: (b.y - a.y) / CGFloat(max(dt, 1 / 120))))
        }
    }

    /// Where along x a line is between two heights.
    private static func crossing(_ a: CGPoint, _ b: CGPoint, _ low: CGFloat, _ high: CGFloat) -> ClosedRange<CGFloat>? {
        if a.y == b.y { return a.y >= low && a.y <= high ? min(a.x, b.x)...max(a.x, b.x) : nil }
        let t = [(low - a.y) / (b.y - a.y), (high - a.y) / (b.y - a.y)].sorted(), t0 = max(0, t[0]), t1 = min(1, t[1])
        guard t0 <= t1 else { return nil }
        let x = [a.x + (b.x - a.x) * t0, a.x + (b.x - a.x) * t1].sorted()
        return x[0]...x[1]
    }

    private func brush(_ id: Int, _ reach: ClosedRange<CGFloat>, velocity v: CGVector) {
        guard var p = piles[id] else { return }
        let first = max(0, p.index(reach.lowerBound)), last = min(p.heights.count - 1, p.index(reach.upperBound))
        guard first <= last else { return }
        var taken: CGFloat = 0, spots: [Int] = []
        for i in first...last where p.open[i] && p.heights[i] > 0.4 {
            let edge = min(i - first, last - i), share: CGFloat = edge == 0 ? 0.45 : 0.92 // soft shoulders
            taken += p.heights[i] * share
            p.heights[i] *= 1 - share
            spots.append(i)
        }
        guard taken > 0.3 else { return }
        if abs(v.dx) > 60 { // ploughed ahead of the pointer
            let ahead = v.dx > 0 ? last + 1...last + 4 : first - 4...first - 1
            for i in ahead where p.heights.indices.contains(i) && p.open[i] {
                let h = min(limit(p, id, i), p.heights[i] + taken * 0.07)
                taken -= h - p.heights[i]
                p.heights[i] = h
            }
        }
        p.isStale = true
        piles[id] = p
        loose += max(0, taken)
        quietly {
            while loose > 7, falling < 90, let i = spots.randomElement() {
                let volume = min(loose, .random(in: 7...34))
                loose -= volume
                tumble(from: CGPoint(x: p.x(i), y: p.box.maxY + 4), volume: volume,
                       velocity: CGVector(dx: v.dx * 0.8, dy: max(v.dy, 0) * 0.6 + 60), off: id)
            }
            loose = min(loose, 40)
            draw(id)
        }
    }

    // MARK: Falling off

    /// Knocks some snow off, in lumps that tumble down the screen.
    private func shed(_ pile: Pile, _ id: Int, share: CGFloat, velocity: CGVector) {
        var p = pile, i = 0
        while i < p.heights.count {
            let width = Int.random(in: 3...8), cells = i..<min(p.heights.count, i + width)
            i += width
            guard share >= 1 || CGFloat.random(in: 0...1) < share * 1.6 else { continue }
            let volume = cells.reduce(CGFloat(0)) { $0 + (p.open[$1] ? p.heights[$1] : 0) }
            for c in cells { p.heights[c] *= share >= 1 ? 0 : 0.25 }
            guard volume > 4, falling < 90 else { continue }
            tumble(from: CGPoint(x: p.x(cells.lowerBound + width / 2), y: p.box.maxY + 3), volume: volume, velocity: velocity, off: id)
        }
        if share < 1, piles[id] != nil { piles[id]!.heights = p.heights; piles[id]!.isStale = true }
    }

    private func tumble(from a: CGPoint, volume: CGFloat, velocity v: CGVector, off source: Int) {
        let s = min(20, 5 + sqrt(volume) * 1.3), g: CGFloat = 820
        let vx = max(-260, min(260, v.dx * 0.25)) + .random(in: -40...40), vy = max(-100, min(220, v.dy * 0.25)) + .random(in: 0...70)
        var time = (vy + sqrt(vy * vy + 2 * g * (a.y + 30))) / g
        func at(_ t: CGFloat) -> CGPoint { CGPoint(x: a.x + vx * t, y: a.y + vy * t - g * t * t / 2) }
        // Look down the way it will fall for something to land on.
        var rest: (id: Int, point: CGPoint)?
        let steps = max(8, Int(time * 60))
        for k in 1...steps {
            let t = time * CGFloat(k) / CGFloat(steps)
            if let hit = catcher(at(t - time / CGFloat(steps)), at(t), except: source) { (rest, time) = (hit, t); break }
        }
        let l = CALayer()
        l.contents = SnowView.image
        l.bounds = CGRect(x: 0, y: 0, width: s, height: s)
        l.position = CGPoint(x: -100, y: -100)
        let move = CAKeyframeAnimation(keyPath: "position")
        move.values = (0...24).map { at(time * CGFloat($0) / 24) }
        let shrink = CABasicAnimation(keyPath: "transform.scale")
        (shrink.fromValue, shrink.toValue) = (1, rest == nil ? 0.45 : 0.8)
        for anim in [move, shrink] as [CAAnimation] { anim.duration = Double(time); anim.limit(to: fps); l.add(anim, forKey: nil) }
        root.addSublayer(l)
        falling += 1
        let box = rest.flatMap { piles[$0.id]?.box }
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(time)) { [weak self] in
            MainActor.assumeIsolated {
                l.removeFromSuperlayer()
                guard let self else { return }
                self.falling -= 1
                if let rest, self.piles[rest.id]?.box == box { self.land(rest.id, at: rest.point, volume: volume) }
            }
        }
    }

    /// A lump comes down on another surface and spreads out, in a puff of powder.
    private func land(_ id: Int, at point: CGPoint, volume: CGFloat) {
        guard var p = piles[id], p.room > 0 else { return }
        let mid = p.index(point.x), reach = 4
        for i in mid - reach...mid + reach where p.heights.indices.contains(i) && p.open[i] {
            let k = CGFloat(i - mid) / CGFloat(reach)
            p.heights[i] = max(p.heights[i], min(limit(p, id, i), p.heights[i] + volume * 0.19 * exp(-k * k * 2.6) * 0.8))
        }
        p.isStale = true
        piles[id] = p
        quietly {
            draw(id)
            guard !isHidden else { return }
            for _ in 0..<min(5, 2 + Int(volume / 14)) { puff(at: point) }
        }
    }

    private func puff(at p: CGPoint) {
        let s = CGFloat.random(in: 3...6), time = Double.random(in: 0.35...0.6), l = CALayer()
        l.contents = SnowView.image
        l.bounds = CGRect(x: 0, y: 0, width: s, height: s)
        l.position = p
        l.opacity = 0
        let dx = CGFloat.random(in: -26...26), up = CGFloat.random(in: 6...18)
        let move = CAKeyframeAnimation(keyPath: "position"), fade = CABasicAnimation(keyPath: "opacity")
        move.values = (0...6).map { k in let t = CGFloat(k) / 6; return CGPoint(x: p.x + dx * t, y: p.y + 4 * up * t * (1 - t)) }
        (fade.fromValue, fade.toValue) = (0.9, 0)
        for a in [move, fade] as [CAAnimation] { a.duration = time; a.limit(to: fps); l.add(a, forKey: nil) }
        root.addSublayer(l)
        DispatchQueue.main.asyncAfter(deadline: .now() + time) { l.removeFromSuperlayer() }
    }

    // MARK: Drawing

    /// A soft white cap, bluer towards its foot where less light gets in.
    private final class PileLayer: CAShapeLayer {
        let shades = [CAShapeLayer(), CAShapeLayer(), CAShapeLayer()]
        override init() {
            super.init()
            fillColor = CGColor(red: 0.97, green: 0.985, blue: 1, alpha: 0.97)
            strokeColor = CGColor(red: 0.62, green: 0.74, blue: 0.88, alpha: 0.55) // still shows on white
            lineWidth = 0.75
            for s in shades { s.fillColor = CGColor(red: 0.66, green: 0.78, blue: 0.93, alpha: 0.17); addSublayer(s) }
        }
        override init(layer: Any) { super.init(layer: layer) }
        required init?(coder: NSCoder) { fatalError() }
    }

    private func draw(_ id: Int) {
        guard let p = piles[id] else { return }
        layers[id]?.position = CGPoint(x: p.box.minX, y: p.box.maxY)
        guard p.isStale else { return }
        piles[id]!.isStale = false
        guard p.room > 0, zip(p.heights, p.open).contains(where: { $0 > 0.4 && $1 }) else {
            layers.removeValue(forKey: id)?.removeFromSuperlayer()
            return
        }
        let l = layers[id] ?? {
            let l = PileLayer()
            root.addSublayer(l)
            layers[id] = l
            return l
        }()
        l.position = CGPoint(x: p.box.minX, y: p.box.maxY)
        l.path = outline(p, 1)
        let isDeep = (p.heights.max() ?? 0) > 6
        for (s, share) in zip(l.shades, [0.62, 0.42, 0.22] as [CGFloat]) { s.path = isDeep ? outline(p, share) : nil }
    }

    private func outline(_ p: Pile, _ share: CGFloat) -> CGPath {
        let path = CGMutablePath()
        var i = 0
        while i < p.heights.count {
            guard p.open[i], p.heights[i] > 0.4 else { i += 1; continue }
            var run: [CGPoint] = []
            let first = i
            while i < p.heights.count, p.open[i], p.heights[i] > 0.4 {
                let x = (CGFloat(i) + 0.5) * Self.cell
                run.append(CGPoint(x: x, y: p.heights[i] * share - p.dip(x))); i += 1
            }
            let (x0, x1) = (CGFloat(first) * Self.cell, CGFloat(i) * Self.cell)
            path.move(to: CGPoint(x: x0, y: -1 - p.dip(x0)))
            path.addLine(to: run[0])
            for k in 1..<max(1, run.count) {
                let m = CGPoint(x: (run[k - 1].x + run[k].x) / 2, y: (run[k - 1].y + run[k].y) / 2)
                path.addQuadCurve(to: m, control: run[k - 1])
            }
            path.addLine(to: run.last!)
            path.addLine(to: CGPoint(x: x1, y: -1 - p.dip(x1)))
            if p.radius > 0 { for q in run.reversed() { path.addLine(to: CGPoint(x: q.x, y: -1 - p.dip(q.x))) } }
            path.closeSubpath()
        }
        return path
    }

    /// For tests.
    var summary: String { order.map { id in piles[id].map { "\(id): max \(Int($0.heights.max() ?? 0)) open \($0.open.filter { $0 }.count)/\($0.heights.count) room \(Int($0.room))" } ?? "" }.joined(separator: ", ") + " falling \(falling)\(isHidden ? " hidden" : "")" }
    func heights(_ id: Int) -> [CGFloat] { piles[id]?.heights ?? [] }
}

func quietly(_ work: () -> Void) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    work()
    CATransaction.commit()
}
