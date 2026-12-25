import AppKit

/// Which screens are showing a full-screen app, or two side by side: they're
/// left clear, but for falling snow if that's everywhere. Asks the window server, which knows for certain, where the size
/// of a window is only a guess. If the call ever goes, nothing counts as full screen.
@MainActor
enum FullScreen {
    private typealias Connection = @convention(c) () -> UInt32
    private typealias Spaces = @convention(c) (UInt32) -> Unmanaged<CFArray>?
    private static let calls: (Connection, Spaces)? = {
        guard let lib = dlopen("/System/Library/PrivateFrameworks/SkyLight.framework/SkyLight", RTLD_LAZY),
              let c = dlsym(lib, "_CGSDefaultConnection"), let s = dlsym(lib, "CGSCopyManagedDisplaySpaces") else { return nil }
        return (unsafeBitCast(c, to: Connection.self), unsafeBitCast(s, to: Spaces.self))
    }()

    private static func list() -> [[String: Any]] { calls.flatMap { $0.1($0.0())?.takeRetainedValue() as? [[String: Any]] } ?? [] }
    private static func ids() -> [(CGDirectDisplayID, String)] {
        NSScreen.screens.map { s in (s.displayID, CGDisplayCreateUUIDFromDisplayID(s.displayID).map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String } ?? "") }
    }

    static func screens() -> Set<CGDirectDisplayID> { screens(in: list(), ids: ids()) }

    /// The screens whose entry passes `test`. With "Displays have separate
    /// Spaces" off, one entry stands for them all.
    nonisolated static func screens(in list: [[String: Any]], ids: [(CGDirectDisplayID, String)],
                                    where test: ([String: Any]) -> Bool = { ($0["Current Space"] as? [String: Any])?["type"] as? Int == 4 }) -> Set<CGDirectDisplayID> {
        var found: Set<CGDirectDisplayID> = []
        for d in list where test(d) {
            if d["Display Identifier"] as? String == "Main" { return Set(ids.map(\.0)) }
            for (id, uuid) in ids where uuid == d["Display Identifier"] as? String { found.insert(id) }
        }
        return found
    }

    /// The full-screen Spaces one screen has, whether or not it's showing them.
    nonisolated static func spaces(of screen: [String: Any]) -> Set<Int> {
        Set((screen["Spaces"] as? [[String: Any]] ?? []).filter { $0["type"] as? Int == 4 }.compactMap { $0["id64"] as? Int })
    }

    // MARK: Before it happens

    private typealias Heard = @convention(c) (UInt32, UnsafeMutableRawPointer?, Int, UnsafeMutableRawPointer?, UInt32) -> Void
    private typealias Register = @convention(c) (UInt32, Heard, UInt32, UnsafeMutableRawPointer?) -> Int32
    private static var known: Set<Int> = []
    private static var entering: (Set<CGDirectDisplayID>) -> Void = { _ in }
    private static var overview: () -> Void = {}

    /// Calls back as an app starts going full screen, before anything moves:
    /// macOS makes the new Space first. Its own notification comes at the end.
    static func watch(_ act: @escaping (Set<CGDirectDisplayID>) -> Void) {
        entering = act
        known = list().reduce(into: []) { $0.formUnion(spaces(of: $1)) }
        guard let calls, let r = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "SLSRegisterConnectionNotifyProc") else { return }
        let spaceCreated: UInt32 = 1327
        _ = unsafeBitCast(r, to: Register.self)(calls.0(), { _, _, _, _, _ in
            if Thread.isMainThread { MainActor.assumeIsolated { FullScreen.heard() } } else { DispatchQueue.main.async { FullScreen.heard() } }
        }, spaceCreated, nil)
    }

    /// Calls back as Mission Control or App Exposé opens and as it starts to
    /// close, before any window moves, and again once it's done. Without it,
    /// the regular look at the windows still notices, only later.
    static func watchOverview(_ act: @escaping () -> Void) {
        overview = act
        guard let calls, let r = dlsym(UnsafeMutableRawPointer(bitPattern: -2), "SLSRegisterConnectionNotifyProc") else { return }
        let turned: UInt32 = 1508, spaceDestroyed: UInt32 = 1326
        for event in [turned, spaceDestroyed] {
            _ = unsafeBitCast(r, to: Register.self)(calls.0(), { _, _, _, _, _ in
                if Thread.isMainThread { MainActor.assumeIsolated { FullScreen.overview() } } else { DispatchQueue.main.async { FullScreen.overview() } }
            }, event, nil)
        }
    }

    private static func heard() {
        let all = list(), before = known
        known = all.reduce(into: []) { $0.formUnion(spaces(of: $1)) }
        let screens = screens(in: all, ids: ids()) { !spaces(of: $0).subtracting(before).isEmpty }
        if !screens.isEmpty { entering(screens) }
    }
}

extension NSWindow.CollectionBehavior {
    /// On every desktop but no full-screen Space: macOS slides the window away
    /// with the desktop, and back again.
    static let desktopsOnly: Self = [.canJoinAllSpaces, .stationary, .fullScreenNone, .ignoresCycle]
}
