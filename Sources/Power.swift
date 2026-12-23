import AppKit
import IOKit.ps

/// Knows when to go easy (battery, Low Power Mode, a hot Mac) and when nobody
/// can see the screen at all (asleep, locked, another user).
@MainActor
final class PowerWatch {
    private(set) var isSaving = false
    private(set) var isAway = false
    private var away: Set<String> = []
    private let onChange: () -> Void
    private var source: CFRunLoopSource?

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
        let me = Unmanaged.passUnretained(self).toOpaque()
        source = IOPSNotificationCreateRunLoopSource({ raw in
            guard let raw else { return }
            let watch = Unmanaged<PowerWatch>.fromOpaque(raw).takeUnretainedValue()
            MainActor.assumeIsolated { watch.update() }
        }, me)?.takeRetainedValue()
        if let source { CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes) }
        observe(.default, .NSProcessInfoPowerStateDidChange) { _ in }
        observe(.default, ProcessInfo.thermalStateDidChangeNotification) { _ in }
        let ws = NSWorkspace.shared.notificationCenter
        pair(ws, NSWorkspace.screensDidSleepNotification, NSWorkspace.screensDidWakeNotification, "asleep")
        pair(ws, NSWorkspace.sessionDidResignActiveNotification, NSWorkspace.sessionDidBecomeActiveNotification, "switched")
        pair(DistributedNotificationCenter.default(), .init("com.apple.screenIsLocked"), .init("com.apple.screenIsUnlocked"), "locked")
        isSaving = Self.shouldSave()
    }

    private func pair(_ c: NotificationCenter, _ begin: Notification.Name, _ end: Notification.Name, _ why: String) {
        observe(c, begin) { $0.away.insert(why) }
        observe(c, end) { $0.away.remove(why) }
    }

    private func observe(_ c: NotificationCenter, _ name: Notification.Name, _ change: @escaping @MainActor (PowerWatch) -> Void) {
        c.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { if let self { change(self); self.update() } }
        }
    }

    private func update() {
        let (saving, gone) = (Self.shouldSave(), !away.isEmpty)
        guard saving != isSaving || gone != isAway else { return }
        (isSaving, isAway) = (saving, gone)
        SnowLog.write("power: saving=\(saving) away=\(away.sorted())")
        onChange()
    }

    private static func shouldSave() -> Bool {
        let info = ProcessInfo.processInfo
        if info.isLowPowerModeEnabled || info.thermalState == .serious || info.thermalState == .critical { return true }
        guard let snapshot = IOPSCopyPowerSourcesInfo()?.takeRetainedValue() else { return false }
        return IOPSGetProvidingPowerSourceType(snapshot)?.takeUnretainedValue() as String? == kIOPMBatteryPowerKey
    }
}

extension CAAnimation {
    /// Asks macOS to redraw for this animation no more often than `fps`.
    func limit(to fps: Float) { preferredFrameRateRange = CAFrameRateRange(minimum: min(fps, 10), maximum: fps, preferred: fps) }
}
