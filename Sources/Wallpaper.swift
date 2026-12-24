import AppKit
import CoreImage.CIFilterBuiltins
import Vision

/// Finds what stands in the foreground of the wallpaper, so that snow can fall
/// behind it. Everything happens on this Mac, once per picture.
enum Wallpaper {
    struct Cutout { let image: CGImage; let gravity: CALayerContentsGravity }

    @MainActor static func url(for screen: NSScreen) -> URL? { NSWorkspace.shared.desktopImageURL(for: screen) }

    @MainActor static func gravity(for screen: NSScreen) -> CALayerContentsGravity? {
        let o = NSWorkspace.shared.desktopImageOptions(for: screen) ?? [:]
        let clips = o[.allowClipping] as? Bool ?? true
        switch NSImageScaling(rawValue: o[.imageScaling] as? UInt ?? 3) {
        case .scaleProportionallyUpOrDown: return clips ? .resizeAspectFill : .resizeAspect
        case .scaleAxesIndependently: return .resize
        default: return nil // centred or tiled: can't be sure of lining up
        }
    }

    static func cutout(_ url: URL, gravity: CALayerContentsGravity, maxPixels: Int) -> Cutout? {
        // Apple's own moving or time-of-day wallpapers aren't a single picture.
        guard !url.path.hasPrefix("/System/"), let src = CGImageSourceCreateWithURL(url as CFURL, nil), CGImageSourceGetCount(src) == 1,
              let img = CGImageSourceCreateThumbnailAtIndex(src, 0, [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
                                                                   kCGImageSourceThumbnailMaxPixelSize: maxPixels] as CFDictionary) else { return nil }
        let handler = VNImageRequestHandler(cgImage: img), ask = VNGenerateForegroundInstanceMaskRequest()
        guard (try? handler.perform([ask])) != nil, let found = ask.results?.first, !found.allInstances.isEmpty,
              let mask = try? found.generateScaledMaskForImage(forInstances: found.allInstances, from: handler) else { return nil }
        let picture = CIImage(cgImage: img), whole = picture.extent
        var m = CIImage(cvPixelBuffer: mask)
        m = m.transformed(by: CGAffineTransform(scaleX: whole.width / m.extent.width, y: whole.height / m.extent.height))
        m = m.clampedToExtent().applyingGaussianBlur(sigma: Double(whole.width) / 700).cropped(to: whole) // no hard outline
        let blend = CIFilter.blendWithMask()
        (blend.inputImage, blend.maskImage, blend.backgroundImage) = (picture, m, CIImage.empty())
        let space = img.colorSpace ?? CGColorSpace(name: CGColorSpace.sRGB)!
        guard let out = blend.outputImage, let cg = CIContext().createCGImage(out, from: whole, format: .RGBA8, colorSpace: space) else { return nil }
        return Cutout(image: cg, gravity: gravity)
    }
}

/// A second, farther snowfall on one screen's desktop: in front of the
/// wallpaper, behind its foreground, the icons and every window.
@MainActor
final class WallpaperSnow {
    private let screen: NSScreen
    let field: SnowField
    private var window: SnowWindow?
    /// A full-screen app is in front.
    var isCovered = false { didSet { if isCovered != oldValue { window?.fade(in: !isCovered) } } }
    private var cutout: Wallpaper.Cutout?
    private var shown: URL?
    private var calmAt: CFTimeInterval = 0 // no cutout before then: the wallpaper may still be changing
    var fps: Float = 60

    init(screen: NSScreen, amount: Double, wind: Wind) {
        self.screen = screen
        field = SnowField(size: screen.frame.size, amount: amount, wind: wind, now: CACurrentMediaTime())
    }

    /// Follows wallpaper changes; until a foreground is found, stays hidden.
    func tick(_ now: CFTimeInterval) {
        guard !isCovered else { return }
        look()
        if window == nil, cutout != nil, now >= calmAt { open(); fadeIn() }
        guard let window, window.occlusionState.contains(.visible) else { return } // covered: nothing to do
        if field.advance(to: now) { window.snow.show(field, fps: fps) }
    }

    private func look() {
        let url = Wallpaper.url(for: screen)
        guard url != shown else { return }
        // The cutout belongs to the old picture, so it goes straight away.
        calmAt = max(calmAt, CACurrentMediaTime() + (shown == nil ? 0 : 1.2))
        shown = url
        cutout = nil
        close()
        guard let url, let gravity = Wallpaper.gravity(for: screen) else { return }
        let pixels = Int(max(screen.frame.width, screen.frame.height) * screen.backingScaleFactor)
        DispatchQueue.global(qos: .utility).async {
            let c = Wallpaper.cutout(url, gravity: gravity, maxPixels: pixels)
            DispatchQueue.main.async { MainActor.assumeIsolated { [weak self] in
                guard let self, self.shown == url else { return }
                SnowLog.write("wallpaper foreground: \(c == nil ? "none" : "found")")
                self.cutout = c // shown by the next tick, once things are calm
            } }
        }
    }

    /// Light and dark mode may have different wallpapers. Take the cutout down
    /// before the picture beneath it changes; it returns if nothing did.
    func appearanceChanged() {
        close()
        calmAt = CACurrentMediaTime() + 2
    }

    /// Another Space can have another wallpaper.
    func spaceChanged() {
        look()
        if window != nil { open() }
    }

    private func fadeIn() {
        guard let window else { return }
        window.alphaValue = 0
        NSAnimationContext.runAnimationGroup { $0.duration = 0.6; window.animator().alphaValue = 1 }
    }

    private func open() {
        guard let cutout else { return }
        let old = window
        let w = SnowWindow(screen: screen)
        w.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.desktopIconWindow)) - 1)
        let front = CALayer()
        front.frame = CGRect(origin: .zero, size: screen.frame.size)
        front.contentsGravity = cutout.gravity
        front.masksToBounds = true
        front.contents = cutout.image
        front.zPosition = 10
        quietly { w.snow.layer?.addSublayer(front) }
        _ = field.advance(to: CACurrentMediaTime())
        w.snow.show(field, fps: fps)
        w.orderFrontRegardless()
        window = w
        if let old { DispatchQueue.main.async { old.orderOut(nil) } }
    }

    func close() { window?.orderOut(nil); window = nil }

    /// Lets the last flakes fade before closing.
    func melt() {
        field.clear()
        window?.snow.show(field, fps: fps)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { self.close() }
    }

    var number: Int? { window?.windowNumber }
}
