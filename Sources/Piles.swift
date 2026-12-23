import AppKit

/// One ordinary app window, in a screen's own coordinates (origin bottom left).
struct WindowBox: Equatable { let id: Int; var rect: CGRect }

/// What is on screen now. Reads only positions, which needs no permission.
struct Desktop {
    var windows: [WindowBox] = [] // front to back
    var menuBar: CGFloat = 0 // its height, 0 when hidden (full screen)

    @MainActor static func read(_ screen: NSScreen) -> Desktop {
        var d = Desktop()
        let me = ProcessInfo.processInfo.processIdentifier
        let primary = NSScreen.screens.first?.frame.height ?? 0
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        for w in list {
            guard let layer = w[kCGWindowLayer as String] as? Int, layer == 0 || layer == 24,
                  let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b),
                  let id = w[kCGWindowNumber as String] as? Int else { continue }
            let local = CGRect(x: r.minX - screen.frame.minX, y: primary - r.maxY - screen.frame.minY, width: r.width, height: r.height)
            guard local.intersects(CGRect(origin: .zero, size: screen.frame.size)) else { continue }
            if layer == 24 {
                if w[kCGWindowOwnerName as String] as? String == "Window Server" { d.menuBar = r.height }
            } else if (w[kCGWindowOwnerPID as String] as? Int32) != me, r.width >= 120, r.height >= 60,
                      (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.05 {
                d.windows.append(WindowBox(id: id, rect: local))
            }
        }
        return d
    }
}

/// Snow lying along the tops of windows. Flakes land and build it up; moving a
/// window quickly shakes it off, and closing one drops the lot.
@MainActor
final class Piles {
    private static let cell: CGFloat = 6
    private static let deepest: CGFloat = 20

    private struct Pile {
        var box: CGRect
        var heights: [CGFloat]
        var open: [Bool] // not covered by a window in front
        var room: CGFloat
        var movedAt: CFTimeInterval = 0
    }

    private let size: CGSize
    private var piles: [Int: Pile] = [:]
    private var order: [Int] = []
    private var resting: [Int: Pile] = [:] // windows on other Spaces keep their snow
    private var layers: [Int: CAShapeLayer] = [:]
    private var root = CALayer()
    private var falling = 0
    var fps: Float = 60

    init(size: CGSize) { self.size = size }

    func install(in parent: CALayer) {
        root = CALayer()
        parent.addSublayer(root)
        layers = [:]
        quietly { piles.keys.forEach(draw) }
    }

    /// Takes in the latest window positions. Returns the windows that moved.
    @discardableResult
    func update(_ desktop: Desktop, now: CFTimeInterval, spaceChanged: Bool = false) -> Set<Int> {
        var moved: Set<Int> = []
        // A window that fills the screen has no gap above it, so its snow lies in
        // the empty strip along the foot of the menu bar, below the menus' names.
        let strip = desktop.menuBar > 0 ? max(0, min(10, (desktop.menuBar - 14) / 2)) : 0
        let ceiling = size.height - desktop.menuBar
        let seen = Set(desktop.windows.map(\.id))
        for (id, p) in piles where !seen.contains(id) {
            if spaceChanged { resting[id] = p } else { shed(id, share: 1, velocity: .zero) }
            piles[id] = nil
            layers.removeValue(forKey: id)?.removeFromSuperlayer()
            moved.insert(id)
        }
        order = desktop.windows.map(\.id)
        for w in desktop.windows {
            let count = max(1, Int(w.rect.width / Self.cell))
            var p = piles[w.id] ?? resting.removeValue(forKey: w.id)
                ?? Pile(box: w.rect, heights: Array(repeating: 0, count: count), open: [], room: 0, movedAt: now)
            let (dx, dy) = (w.rect.minX - p.box.minX, w.rect.maxY - p.box.maxY)
            if p.heights.count != count || p.open.count != count { // resized, or new: both lists must keep the window's width
                p.heights = (0..<count).map { $0 < p.heights.count ? p.heights[$0] : 0 }
                p.open = (0..<count).map { $0 < p.open.count && p.open[$0] }
            }
            let old = piles[w.id]?.box
            p.box = w.rect
            p.room = max(0, min(Self.deepest, max(ceiling - w.rect.maxY - 2, min(strip, ceiling + strip - w.rect.maxY))))
            if p.room < 4 { p.room = 0 }
            piles[w.id] = p
            if let old, old != w.rect {
                moved.insert(w.id)
                let dt = CGFloat(min(max(now - p.movedAt, 1 / 120), 0.5))
                let v = CGVector(dx: dx / dt, dy: dy / dt), speed = hypot(v.dx, v.dy)
                if speed > 350 { shed(w.id, share: min(0.22, (speed - 350) / 9000), velocity: v) }
            }
            piles[w.id]?.movedAt = now
        }
        uncover()
        quietly { piles.keys.forEach(draw) }
        return moved
    }

    /// Where a flake falling from `a` to `b` comes to rest, if it does.
    func landing(from a: CGPoint, to b: CGPoint) -> (window: Int, point: CGPoint)? {
        for id in order {
            guard let p = piles[id], p.room > 0, a.y > p.box.maxY, b.y < p.box.maxY + p.room else { continue }
            let i = Int((b.x - p.box.minX) / Self.cell)
            guard i > 1, i < p.heights.count - 2, p.open[i] else { continue }
            let top = p.box.maxY + p.heights[i]
            if a.y >= top, b.y <= top { return (id, CGPoint(x: b.x, y: top)) }
        }
        return nil
    }

    func deposit(on id: Int, x: CGFloat, flake: CGFloat) {
        guard var p = piles[id], p.room > 0 else { return }
        let mid = Int((x - p.box.minX) / Self.cell)
        for i in mid - 2...mid + 2 where p.heights.indices.contains(i) {
            let fall: CGFloat = [1, 0.7, 0.3][abs(i - mid)]
            p.heights[i] += flake * 0.045 * fall * (1 - p.heights[i] / p.room) // slows as it deepens
        }
        piles[id] = p
    }

    /// Lets steep snow slump, then redraws. Called twice a second.
    func settle() {
        for id in piles.keys {
            guard var p = piles[id], p.heights.count > 4 else { continue }
            let n = p.heights.count
            for i in 0..<n - 1 {
                let d = p.heights[i] - p.heights[i + 1]
                if abs(d) > 1.2 { p.heights[i] -= d * 0.2; p.heights[i + 1] += d * 0.2 }
            }
            for i in 0..<n { // rounded off towards the window's corners
                p.heights[i] = max(0, min(p.heights[i], p.room, CGFloat(min(i, n - 1 - i)) * 2.2))
            }
            piles[id] = p
        }
        quietly { piles.keys.forEach(draw) }
    }

    private func uncover() {
        for (depth, id) in order.enumerated() {
            guard let p = piles[id] else { continue }
            let front = order[..<depth].compactMap { piles[$0]?.box }.filter { $0.minY <= p.box.maxY + 2 && $0.maxY >= p.box.maxY + 2 }
            piles[id]!.open = p.heights.indices.map { i in
                let x = p.box.minX + (CGFloat(i) + 0.5) * Self.cell
                return x > 0 && x < size.width && !front.contains { x >= $0.minX && x <= $0.maxX }
            }
        }
    }

    private func draw(_ id: Int) {
        guard let p = piles[id] else { return }
        guard p.room > 0, p.heights.contains(where: { $0 > 0.4 }) else {
            layers.removeValue(forKey: id)?.removeFromSuperlayer()
            return
        }
        let l = layers[id] ?? {
            let l = CAShapeLayer()
            l.fillColor = CGColor(red: 0.97, green: 0.985, blue: 1, alpha: 0.97)
            l.strokeColor = CGColor(red: 0.62, green: 0.74, blue: 0.88, alpha: 0.55) // still shows on white
            l.lineWidth = 0.75
            root.addSublayer(l)
            layers[id] = l
            return l
        }()
        let path = CGMutablePath()
        var i = 0
        while i < p.heights.count {
            guard p.open[i], p.heights[i] > 0.4 else { i += 1; continue }
            var run: [CGPoint] = []
            let first = i
            while i < p.heights.count, p.open[i], p.heights[i] > 0.4 {
                run.append(CGPoint(x: (CGFloat(i) + 0.5) * Self.cell, y: p.heights[i])); i += 1
            }
            path.move(to: CGPoint(x: CGFloat(first) * Self.cell, y: -1))
            path.addLine(to: run[0])
            for k in 1..<max(1, run.count) {
                let m = CGPoint(x: (run[k - 1].x + run[k].x) / 2, y: (run[k - 1].y + run[k].y) / 2)
                path.addQuadCurve(to: m, control: run[k - 1])
            }
            path.addLine(to: run.last!)
            path.addLine(to: CGPoint(x: CGFloat(i) * Self.cell, y: -1))
            path.closeSubpath()
        }
        l.path = path
        l.position = CGPoint(x: p.box.minX, y: p.box.maxY)
    }

    /// Knocks some snow off a window, in lumps that tumble down the screen.
    private func shed(_ id: Int, share: CGFloat, velocity: CGVector) {
        guard var p = piles[id] else { return }
        var i = 0
        while i < p.heights.count {
            let width = Int.random(in: 3...8), cells = i..<min(p.heights.count, i + width)
            i += width
            guard share >= 1 || CGFloat.random(in: 0...1) < share * 1.6 else { continue }
            let volume = cells.reduce(CGFloat(0)) { $0 + (p.open[$1] ? p.heights[$1] : 0) }
            for c in cells { p.heights[c] *= share >= 1 ? 0 : 0.25 }
            guard volume > 4, falling < 70 else { continue }
            let x = p.box.minX + CGFloat(cells.lowerBound + width / 2) * Self.cell
            tumble(from: CGPoint(x: x, y: p.box.maxY + 3), size: min(18, 5 + sqrt(volume) * 1.3), velocity: velocity)
        }
        piles[id] = p
    }

    private func tumble(from a: CGPoint, size s: CGFloat, velocity v: CGVector) {
        let vx = max(-260, min(260, v.dx * 0.25)) + .random(in: -40...40), vy = max(-100, min(220, v.dy * 0.25)) + .random(in: 0...70)
        let g: CGFloat = 820, time = (vy + sqrt(vy * vy + 2 * g * (a.y + 30))) / g
        let l = CALayer()
        l.contents = SnowView.image
        l.bounds = CGRect(x: 0, y: 0, width: s, height: s)
        l.position = CGPoint(x: a.x + vx * time, y: -30)
        let move = CAKeyframeAnimation(keyPath: "position")
        move.values = (0...24).map { k -> CGPoint in
            let t = time * CGFloat(k) / 24
            return CGPoint(x: a.x + vx * t, y: a.y + vy * t - g * t * t / 2)
        }
        let shrink = CABasicAnimation(keyPath: "transform.scale")
        (shrink.fromValue, shrink.toValue) = (1, 0.45)
        for anim in [move, shrink] as [CAAnimation] { anim.duration = Double(time); anim.limit(to: fps); l.add(anim, forKey: nil) }
        root.addSublayer(l)
        falling += 1
        DispatchQueue.main.asyncAfter(deadline: .now() + Double(time)) { [weak self] in l.removeFromSuperlayer(); self?.falling -= 1 }
    }

    /// For tests.
    var summary: String { order.map { id in piles[id].map { "\(id): max \(Int($0.heights.max() ?? 0)) open \($0.open.filter { $0 }.count)/\($0.heights.count) room \(Int($0.room))" } ?? "" }.joined(separator: ", ") + " falling \(falling)" }
}

func quietly(_ work: () -> Void) {
    CATransaction.begin()
    CATransaction.setDisableActions(true)
    work()
    CATransaction.commit()
}
