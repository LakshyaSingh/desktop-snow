import AppKit

/// Something snow can lie on, in a screen's own coordinates (origin bottom left).
struct WindowBox: Equatable { let id: Int; var rect: CGRect }

/// What is on screen now. Reads only positions, which needs no permission.
struct Desktop {
    var windows: [WindowBox] = [] // front to back
    var menuBar: CGFloat = 0 // its height, 0 when hidden (full screen)
    var dock: CGRect? // while it's showing along the bottom
    var banners: [CGRect] = [] // notifications
    var isOverview = false // Mission Control or App Exposé has shrunk every window

    @MainActor static func read(_ screen: NSScreen) -> Desktop {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
        let primary = NSScreen.screens.first?.frame.height ?? 0
        var d = parse(list, screen: screen.frame, primary: primary, me: ProcessInfo.processInfo.processIdentifier, notifier: Notifier.pid)
        // macOS sets room aside for the Dock only where it's showing, and not hiding itself.
        let full = CGRect(origin: .zero, size: screen.frame.size)
        let isFullScreen = d.menuBar == 0 && d.windows.contains { $0.rect.minY < 2 && $0.rect.width >= full.width - 2 }
        if screen.visibleFrame.minY - screen.frame.minY > 20, !isFullScreen, let r = Dock.rect() {
            let local = CGRect(x: r.minX - screen.frame.minX, y: primary - r.maxY - screen.frame.minY, width: r.width, height: r.height).insetBy(dx: 1.5, dy: 1)
            if local.width > 80, local.width > local.height, full.insetBy(dx: -4, dy: -4).contains(local) { d.dock = local }
        }
        return d
    }

    static func parse(_ list: [[String: Any]], screen: CGRect, primary: CGFloat, me: Int32, notifier: Int32?) -> Desktop {
        var d = Desktop()
        var shields: [CGRect] = [] // Stage Manager lays one exactly over each thumbnail in its strip
        let full = CGRect(origin: .zero, size: screen.size)
        for w in list {
            guard let layer = w[kCGWindowLayer as String] as? Int, layer >= 0,
                  let b = w[kCGWindowBounds as String] as? NSDictionary, let r = CGRect(dictionaryRepresentation: b),
                  let id = w[kCGWindowNumber as String] as? Int else { continue }
            let local = CGRect(x: r.minX - screen.minX, y: primary - r.maxY - screen.minY, width: r.width, height: r.height)
            guard local.intersects(full) else { continue }
            let owner = w[kCGWindowOwnerName as String] as? String, pid = w[kCGWindowOwnerPID as String] as? Int32
            let seen = (w[kCGWindowAlpha as String] as? Double ?? 1) > 0.05
            if let notifier, pid == notifier {
                // A banner is a small window; if macOS reports one big clear one, it's in its top corner.
                guard seen, layer > 0 else { continue }
                d.banners.append(local.height < full.height * 0.6 ? local : CGRect(x: full.width - 380, y: full.height - 150, width: 380, height: 150))
            } else if owner == "Dock" || owner == "WindowManager" {
                if (1...19).contains(layer), local.insetBy(dx: -2, dy: -2).contains(full) { d.isOverview = true }
                if layer == 0 { shields.append(local) }
            } else if layer == 24 {
                if owner == "Window Server" { d.menuBar = r.height }
            } else if layer == 0, pid != me, r.width >= 120, r.height >= 60, seen {
                d.windows.append(WindowBox(id: id, rect: local))
            }
        }
        // The thumbnails are drawn at a slant, so snow on them would float. It waits for the real window.
        d.windows.removeAll { w in shields.contains { abs($0.minX - w.rect.minX) < 2 && abs($0.minY - w.rect.minY) < 2 && abs($0.width - w.rect.width) < 4 && abs($0.height - w.rect.height) < 4 } }
        return d
    }
}

/// The Dock's exact outline, from a macOS call that isn't documented. If it
/// ever goes, the Dock simply stays bare.
enum Dock {
    private typealias GetRect = @convention(c) (UnsafeMutablePointer<CGRect>) -> Void
    private static let getRect: GetRect? = dlopen("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", RTLD_LAZY)
        .flatMap { dlsym($0, "CoreDockGetRect") }.map { unsafeBitCast($0, to: GetRect.self) }

    /// Measured from the top left of the main screen.
    static func rect() -> CGRect? {
        guard let getRect else { return nil }
        var r = CGRect.zero
        getRect(&r)
        return r.isEmpty || r.isInfinite || r.isNull ? nil : r
    }

    /// How far to either side of the pointer icons grow, or show their names.
    static var stir: CGFloat {
        let d = UserDefaults(suiteName: "com.apple.dock")
        return d?.bool(forKey: "magnification") == true ? max(60, d?.double(forKey: "largesize") ?? 100) * 1.2 : 45
    }
}

/// The part of macOS that shows notifications.
@MainActor
enum Notifier {
    private static var app: NSRunningApplication?
    static var pid: Int32? {
        if app == nil || app?.isTerminated == true { app = NSRunningApplication.runningApplications(withBundleIdentifier: "com.apple.notificationcenterui").first }
        return app?.processIdentifier
    }
}
