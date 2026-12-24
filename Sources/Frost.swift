import AppKit

/// Real-looking frost in the corners of the screen.
/// The pointer or a finger wipes them away and they slowly freeze over again. Split into
/// tiles so a wipe only redraws what it touched.
@MainActor
final class Frost {
    private static let tile: CGFloat = 96
    nonisolated private static let scale: CGFloat = 2

    private final class Tile {
        let frame: CGRect, whole: CGImage, ctx: CGContext
        var parted: CGImage? // the same ice, kept off the tree
        var isParted = false
        var pristine: CGImage { isParted ? parted ?? whole : whole }
        var thaw = 0 { didSet { if thaw < 15 { wiped = [] } } } // steps left until frozen over again; by 14, half back
        var wiped: Set<Int> = [] // which spots of `spots` are clear
        lazy var spots: [CGRect] = {
            let n = max(1, (frame.width / 24).rounded()), m = max(1, (frame.height / 24).rounded()), w = frame.width / n, h = frame.height / m
            return (0..<Int(n * m)).map { CGRect(x: frame.minX + CGFloat($0 % Int(n)) * w, y: frame.minY + CGFloat($0 / Int(n)) * h, width: w, height: h) }
        }()
        var layer = CALayer()
        init?(frame: CGRect, pristine: CGImage) {
            guard let c = CGContext(data: nil, width: pristine.width, height: pristine.height, bitsPerComponent: 8, bytesPerRow: 0,
                                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
            (self.frame, whole, ctx) = (frame, pristine, c)
            c.scaleBy(x: CGFloat(pristine.width) / frame.width, y: CGFloat(pristine.height) / frame.height)
            c.draw(pristine, in: CGRect(origin: .zero, size: frame.size))
        }
    }

    private let size: CGSize
    private var tiles: [Tile] = []
    private var root = CALayer()
    private var last: CGPoint?
    private var refrozen: CFTimeInterval = 0

    init(size: CGSize) {
        self.size = size
        let seed = UInt64.random(in: 1...UInt64.max)
        DispatchQueue.global(qos: .userInitiated).async {
            let image = Self.grow(size: size, seed: seed)
            DispatchQueue.main.async { MainActor.assumeIsolated { [weak self] in self?.cut(image) } }
        }
    }

    func install(in parent: CALayer) {
        root = CALayer()
        parent.addSublayer(root)
        tiles.forEach(add)
    }

    private func add(_ t: Tile) {
        t.layer = CALayer()
        t.layer.frame = t.frame
        t.layer.contents = t.thaw > 0 ? t.ctx.makeImage() : t.pristine
        if banners.contains(where: { $0.intersects(t.frame) }) { t.layer.opacity = 0 }
        root.addSublayer(t.layer)
    }

    private func cut(_ image: CGImage?) {
        guard let image else { return }
        let k = Self.scale, H = CGFloat(image.height)
        for x in stride(from: CGFloat(0), to: size.width, by: Self.tile) {
            for y in stride(from: CGFloat(0), to: size.height, by: Self.tile) {
                let r = CGRect(x: x, y: y, width: min(Self.tile, size.width - x), height: min(Self.tile, size.height - y))
                let px = CGRect(x: r.minX * k, y: H - r.maxY * k, width: r.width * k, height: r.height * k).integral
                // Only the edge band has any ice; the middle needs no layers at all.
                guard Self.depth(near: r, in: size) else { continue }
                // Trimmed to the ice in it: clear pixels cost as much to blend.
                guard let part = image.cropping(to: px), let box = Self.iceBounds(part), let ice = part.cropping(to: box), let copy = Self.detached(ice) else { continue }
                let trimmed = CGRect(x: r.minX + box.minX / k, y: r.maxY - box.maxY / k, width: box.width / k, height: box.height / k)
                if let t = Tile(frame: trimmed, pristine: copy) { tiles.append(t) }
            }
        }
        part()
        quietly { tiles.forEach(add) }
        let creep = CABasicAnimation(keyPath: "opacity")
        (creep.fromValue, creep.duration) = (0, 5)
        creep.limit(to: 20)
        root.allowsGroupOpacity = false // fade each tile, not a copy of the whole screen
        root.add(creep, forKey: "creep")
    }

    /// Where a Christmas tree stands. Ice keeps off it wherever it can be seen.
    var tree: CGRect? { didSet { if tree != oldValue { part(); see(windows) } } }
    private var windows: [CGRect] = []

    private func part() {
        for t in tiles {
            t.parted = nil
            guard let tree, let shape = Tree.outline, t.frame.intersects(tree.insetBy(dx: -20, dy: -20)) else { continue }
            t.parted = drawImage(width: t.frame.width, height: t.frame.height, scale: Self.scale) { ctx in
                ctx.draw(t.whole, in: CGRect(origin: .zero, size: t.frame.size))
                ctx.setBlendMode(.destinationOut)
                ctx.setShadow(offset: .zero, blur: 16 * Self.scale, color: CGColor(gray: 0, alpha: 1)) // a soft edge
                for _ in 0..<2 { ctx.draw(shape, in: tree.offsetBy(dx: -t.frame.minX, dy: -t.frame.minY)) }
            }
        }
    }

    /// Takes in where windows are: over an app, which hides the tree, the ice stays whole.
    func see(_ windows: [CGRect]) {
        self.windows = windows
        for t in tiles {
            let middle = CGPoint(x: t.frame.midX, y: t.frame.midY)
            let part = t.parted != nil && !windows.contains { $0.contains(middle) }
            guard part != t.isParted else { continue }
            t.isParted = part
            t.thaw = 0
            t.ctx.setBlendMode(.copy)
            t.ctx.draw(t.pristine, in: CGRect(origin: .zero, size: t.frame.size))
            let fade = CATransition()
            (fade.type, fade.duration) = (.fade, 0.4)
            t.layer.add(fade, forKey: "part")
            quietly { t.layer.contents = t.pristine }
        }
    }

    /// Clears the ice from in front of notifications while they're up.
    var banners: [CGRect] = [] {
        didSet {
            guard banners != oldValue else { return }
            for t in tiles { t.layer.opacity = banners.contains { $0.intersects(t.frame) } ? 0 : 1 } // fades
        }
    }

    /// Where there's ice to touch, with room for a fingertip that lands just off
    /// it. What it covered can be reached once it's wiped away.
    var ice: [CGRect] {
        tiles.flatMap { t in
            banners.contains { $0.intersects(t.frame) } ? [] : t.wiped.isEmpty ? [t.frame.insetBy(dx: -16, dy: -16)] : t.spots.indices.filter { !t.wiped.contains($0) }.map { t.spots[$0] }
        }
    }

    /// A finger came down, and melts the spot under it.
    func touch(at p: CGPoint) { last = p; pointer(at: p, radius: Self.finger) }
    func lift() { last = nil }
    static let finger: CGFloat = 42

    /// The pointer moved: melt a path between here and where it was.
    func pointer(at p: CGPoint, radius r: CGFloat = 30) {
        defer { last = p }
        let edge = min(p.x, p.y, size.width - p.x, size.height - p.y)
        guard edge > -40, edge < 190, let from = last else { return }
        let reach = CGRect(x: min(from.x, p.x), y: min(from.y, p.y), width: abs(from.x - p.x), height: abs(from.y - p.y)).insetBy(dx: -r, dy: -r)
        guard reach.width < 700, reach.height < 700 else { return }
        let steps = max(1, Int(hypot(p.x - from.x, p.y - from.y) / 10))
        quietly {
            for t in tiles where t.frame.intersects(reach) {
                t.ctx.setBlendMode(.destinationOut)
                for i in 0...steps {
                    let u = CGFloat(i) / CGFloat(steps), c = CGPoint(x: from.x + (p.x - from.x) * u - t.frame.minX, y: from.y + (p.y - from.y) * u - t.frame.minY)
                    t.ctx.drawRadialGradient(Self.melt, startCenter: c, startRadius: 0, endCenter: c, endRadius: r, options: [])
                    for (n, s) in t.spots.enumerated() where hypot(s.midX - t.frame.minX - c.x, s.midY - t.frame.minY - c.y) < r * 0.7 { t.wiped.insert(n) }
                }
                t.thaw = 28
                t.layer.contents = t.ctx.makeImage()
            }
        }
    }

    /// Freezes wiped patches over again in about a minute.
    func tick(_ now: CFTimeInterval) {
        guard now - refrozen > 2 else { return }
        refrozen = now
        for t in tiles where t.thaw > 0 {
            t.thaw -= 1
            let box = CGRect(origin: .zero, size: t.frame.size), a: CGFloat = t.thaw == 0 ? 1 : 0.1
            if t.thaw < 22 { // a pause first, so a wipe stays clear for a while
                t.ctx.setBlendMode(.destinationOut)
                t.ctx.setFillColor(CGColor(gray: 0, alpha: a)); t.ctx.fill(box)
                t.ctx.setBlendMode(.plusLighter)
                t.ctx.setAlpha(a); t.ctx.draw(t.pristine, in: box); t.ctx.setAlpha(1)
                quietly { t.layer.contents = t.thaw == 0 ? t.pristine : t.ctx.makeImage() }
            }
        }
    }

    private static let melt = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [CGColor(gray: 0, alpha: 0.75), CGColor(gray: 0, alpha: 0.5), CGColor(gray: 0, alpha: 0)] as CFArray, locations: [0, 0.6, 1])!

    nonisolated private static func detached(_ i: CGImage) -> CGImage? {
        drawImage(width: CGFloat(i.width), height: CGFloat(i.height), scale: 1) { $0.draw(i, in: CGRect(x: 0, y: 0, width: i.width, height: i.height)) }
    }

    /// The part of an image with anything in it, in its own pixels.
    private static func iceBounds(_ i: CGImage) -> CGRect? {
        let w = i.width, h = i.height
        var bytes = [UInt8](repeating: 0, count: w * h)
        guard let c = CGContext(data: &bytes, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w, space: CGColorSpaceCreateDeviceGray(),
                                bitmapInfo: CGImageAlphaInfo.alphaOnly.rawValue) else { return nil }
        c.draw(i, in: CGRect(x: 0, y: 0, width: w, height: h))
        var (x0, y0, x1, y1) = (w, h, -1, -1)
        for y in 0..<h { for x in 0..<w where bytes[y * w + x] > 1 { x0 = min(x0, x); x1 = max(x1, x); y0 = min(y0, y); y1 = max(y1, y) } }
        return x1 < 0 ? nil : CGRect(x: x0, y: y0, width: x1 - x0 + 1, height: y1 - y0 + 1)
    }

    /// Where ice can be at all: the four corners.
    nonisolated private static func depth(near r: CGRect, in s: CGSize) -> Bool {
        (r.minX < 420 || r.maxX > s.width - 420) && (r.minY < 420 || r.maxY > s.height - 420)
    }

    /// Lays a different frozen corner in each corner of the screen. They were
    /// grown by the crystal simulation in art/frost.metal.
    nonisolated private static func grow(size s: CGSize, seed: UInt64) -> CGImage? {
        var rng = Seeded(state: seed)
        let ice = [1, 2, 3, 4].shuffled(using: &rng).compactMap { asset("frost-\($0)") }
        guard ice.count == 4 else { return nil }
        let room = min(1, s.width / 1300) // smaller on small screens
        return drawImage(width: s.width, height: s.height, scale: scale) { ctx in
            ctx.interpolationQuality = .high
            for (i, image) in ice.enumerated() {
                let right = i % 2 == 1, top = i < 2, side = (top ? 285 : 400) * room * .random(in: 0.92...1.06, using: &rng)
                ctx.saveGState()
                ctx.translateBy(x: right ? s.width : 0, y: top ? s.height : 0) // each picture's corner is its top left
                ctx.scaleBy(x: right ? -1 : 1, y: top ? 1 : -1)
                if Bool.random(using: &rng) { ctx.concatenate(CGAffineTransform(a: 0, b: -1, c: -1, d: 0, tx: 0, ty: 0)) } // or mirrored on its diagonal
                ctx.draw(image, in: CGRect(x: 0, y: -side, width: side, height: side))
                ctx.restoreGState()
            }
            // Thinner over the menu bar, so it stays readable.
            ctx.setBlendMode(.destinationOut)
            let fade = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [0.0, 0.5].map { CGColor(gray: 0, alpha: $0) } as CFArray, locations: [0, 1])!
            ctx.drawLinearGradient(fade, start: CGPoint(x: 0, y: s.height - 105), end: CGPoint(x: 0, y: s.height - 32), options: .drawsAfterEndLocation)
        }
    }
}

struct Seeded: RandomNumberGenerator {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
