// Draws the disk image's window background, at normal and Retina size.
// Usage: dmg-background <out.tiff>
import AppKit
let W: CGFloat = 640, H: CGFloat = 420, sp = CGColorSpace(name: CGColorSpace.sRGB)!
func col(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: r, green: g, blue: b, alpha: a) }
func draw(_ c: CGContext) {
    var s: UInt64 = 21; func rnd(_ a: CGFloat, _ b: CGFloat) -> CGFloat { s = s &* 6364136223846793005 &+ 1442695040888963407; return a + (b - a) * CGFloat(s >> 33) / CGFloat(1 << 31) }
    func fill(_ colors: [CGColor], _ from: CGFloat, _ to: CGFloat) { c.drawLinearGradient(CGGradient(colorsSpace: sp, colors: colors as CFArray, locations: nil)!, start: CGPoint(x: 0, y: from), end: CGPoint(x: 0, y: to), options: [.drawsBeforeStartLocation, .drawsAfterEndLocation]) }
    fill([col(0.07, 0.13, 0.31), col(0.24, 0.37, 0.62), col(0.45, 0.55, 0.75)], H, 120)
    // Mid blue behind the names, which Finder writes in black or white
    for (base, amp, wave, tone) in [(150, 20, 1.5, (0.43, 0.53, 0.74)), (88, 14, 2.1, (0.56, 0.66, 0.84)), (46, 11, 1.2, (0.80, 0.87, 0.96))] as [(CGFloat, CGFloat, CGFloat, (CGFloat, CGFloat, CGFloat))] {
        func y(_ x: CGFloat) -> CGFloat { base + amp * sin(x / W * 2 * .pi * wave + base) }
        let p = CGMutablePath(); p.move(to: .zero); for x in stride(from: CGFloat(0), through: W, by: 4) { p.addLine(to: CGPoint(x: x, y: y(x))) }; p.addLine(to: CGPoint(x: W, y: 0)); p.closeSubpath()
        c.setFillColor(col(tone.0, tone.1, tone.2)); c.addPath(p); c.fillPath()
        guard base < 100 else { continue }
        for x in base > 60 ? [28, 60, 300, 338, 590, 618] : [14, 108, 545, 632] as [CGFloat] { let h = rnd(base > 60 ? 40 : 66, base > 60 ? 58 : 92), f = y(x) - 4
            for i in 0..<5 { let k = CGFloat(i), t = f + h - k * h * 0.17, w = h * (0.10 + k * 0.052), l = t - h * 0.30, q = CGMutablePath()
                q.move(to: CGPoint(x: x, y: t)); q.addLine(to: CGPoint(x: x + w, y: l)); q.addQuadCurve(to: CGPoint(x: x - w, y: l), control: CGPoint(x: x, y: l + h * 0.05)); q.closeSubpath()
                c.setFillColor(base > 60 ? col(0.17, 0.29, 0.44) : col(0.06, 0.17, 0.25)); c.addPath(q); c.fillPath()
                let n = CGMutablePath(); n.move(to: CGPoint(x: x, y: t)); n.addLine(to: CGPoint(x: x - w * 0.62, y: t - h * 0.185)); n.addQuadCurve(to: CGPoint(x: x + w * 0.3, y: t - h * 0.1), control: CGPoint(x: x - w * 0.1, y: t - h * 0.11)); n.closeSubpath()
                c.setFillColor(col(0.92, 0.96, 1, 0.9)); c.addPath(n); c.fillPath() } }
    }
    for _ in 0..<95 { let r = rnd(0.7, 2.6); c.setFillColor(col(1, 1, 1, rnd(0.35, 0.9))); c.fillEllipse(in: CGRect(x: rnd(0, W), y: rnd(40, H), width: r * 2, height: r * 2)) }
    // Arrow
    c.setStrokeColor(col(1, 1, 1, 0.92)); c.setLineWidth(5); c.setLineCap(.round); c.setLineJoin(.round)
    c.move(to: CGPoint(x: 278, y: 222)); c.addQuadCurve(to: CGPoint(x: 360, y: 222), control: CGPoint(x: 319, y: 240)); c.strokePath()
    c.move(to: CGPoint(x: 345, y: 236)); c.addLine(to: CGPoint(x: 361, y: 221)); c.addLine(to: CGPoint(x: 342, y: 211)); c.strokePath()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: c, flipped: false)
    let font = NSFont(descriptor: NSFont.systemFont(ofSize: 25, weight: .semibold).fontDescriptor.withDesign(.rounded)!, size: 25)!, shade = NSShadow(); shade.shadowColor = NSColor(white: 0, alpha: 0.35); shade.shadowBlurRadius = 5
    for (t, f, y) in [("Desktop Snow", font, 363), ("Drag the snowflake into Applications", NSFont.systemFont(ofSize: 13, weight: .medium), 341)] as [(String, NSFont, CGFloat)] {
        let a = NSAttributedString(string: t, attributes: [.font: f, .foregroundColor: NSColor.white, .shadow: shade]); a.draw(at: CGPoint(x: (W - a.size().width) / 2, y: y)) }
}
let image = NSImage(size: NSSize(width: W, height: H))
for k in [1, 2] as [CGFloat] {
    let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(W * k), pixelsHigh: Int(H * k), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    let g = NSGraphicsContext(bitmapImageRep: r)!; NSGraphicsContext.current = g; g.cgContext.scaleBy(x: k, y: k); draw(g.cgContext); r.size = NSSize(width: W, height: H); image.addRepresentation(r)
}
try! image.tiffRepresentation(using: .lzw, factor: 0)!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
