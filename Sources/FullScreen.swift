import AppKit

/// Which screens are showing a full-screen app, or two side by side: they're
/// left clear. Asks the window server, which knows for certain, where the size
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

    static func screens() -> Set<CGDirectDisplayID> {
        guard let calls, let list = calls.1(calls.0())?.takeRetainedValue() as? [[String: Any]] else { return [] }
        let ids = NSScreen.screens.map { s in (s.displayID, CGDisplayCreateUUIDFromDisplayID(s.displayID).map { CFUUIDCreateString(nil, $0.takeRetainedValue()) as String } ?? "") }
        return screens(in: list, ids: ids)
    }

    /// With "Displays have separate Spaces" off, one entry stands for every screen.
    nonisolated static func screens(in list: [[String: Any]], ids: [(CGDirectDisplayID, String)]) -> Set<CGDirectDisplayID> {
        var found: Set<CGDirectDisplayID> = []
        for d in list where ((d["Current Space"] as? [String: Any])?["type"] as? Int) == 4 {
            if d["Display Identifier"] as? String == "Main" { return Set(ids.map(\.0)) }
            for (id, uuid) in ids where uuid == d["Display Identifier"] as? String { found.insert(id) }
        }
        return found
    }
}

extension NSWindow {
    /// Steps aside for a full-screen app, or comes back.
    func fade(in shows: Bool) {
        if shows { alphaValue = 0 }
        NSAnimationContext.runAnimationGroup { $0.duration = shows ? 0.5 : 0.2; animator().alphaValue = shows ? 1 : 0 }
    }
}
