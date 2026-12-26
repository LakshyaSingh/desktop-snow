import AppKit
import CryptoKit

/// Fetches a new version when you click Update, makes sure it's genuine, puts
/// it in place of this one and reopens. Until the very last step this copy is
/// left alone, so if anything is wrong it simply carries on.
@MainActor
final class Updater: ObservableObject {
    enum Step: Equatable { case ready, downloading(Double), installing, failed }
    static let shared = Updater()
    @Published private(set) var step = Step.ready

    /// Goes with a private key that isn't in this project; see tools/sign-update.swift.
    nonisolated static let key = "EKpeqJs0VvbYc+FMceEmJ3U1HZnq/Ex+DN0SEcxVe90="
    private static let releases = "https://github.com/LakshyaSingh/desktop-snow/releases/download"
    private nonisolated static let limit = 200_000_000 // bytes; it's about 12 million

    /// Not when it's opened straight from the disk image, or somewhere only an administrator can change.
    static var canInstall: Bool {
        let app = Bundle.main.bundleURL, files = FileManager.default
        return app.pathExtension == "app" && !app.path.contains("/AppTranslocation/")
            && files.isWritableFile(atPath: app.path) && files.isWritableFile(atPath: app.deletingLastPathComponent().path)
    }

    private var watching: NSKeyValueObservation?

    func update(to version: String) {
        switch step { case .ready, .failed: break; default: return }
        step = .downloading(0)
        SnowLog.write("updating to \(version)")
        let name = "Desktop-Snow-\(version).dmg", app = Bundle.main.bundleURL, current = Updates.current, id = Bundle.main.bundleIdentifier ?? ""
        guard let dmg = URL(string: "\(Self.releases)/v\(version)/\(name)"), let sig = URL(string: "\(Self.releases)/v\(version)/\(name).sig") else { return fail("no address") }
        let settings = URLSessionConfiguration.ephemeral // no cookies, nothing kept
        settings.timeoutIntervalForRequest = 30
        settings.timeoutIntervalForResource = 1800
        let session = URLSession(configuration: settings)
        // The signature first: it's tiny, and without one there's no point in the rest.
        session.dataTask(with: sig) { data, response, _ in
            guard (response as? HTTPURLResponse)?.statusCode == 200, let data, data.count < 500, let signature = String(data: data, encoding: .utf8) else {
                session.invalidateAndCancel()
                return Self.onMain { self.fail("no signature") }
            }
            let task = session.downloadTask(with: dmg) { file, response, _ in
                session.finishTasksAndInvalidate()
                guard (response as? HTTPURLResponse)?.statusCode == 200, let file else { return Self.onMain { self.fail("download failed") } }
                // This thread isn't the main one, and the file goes once this returns.
                Self.onMain { self.watching = nil; self.step = .installing }
                do {
                    try Self.install(file, signature: signature, version: version, over: app, current: current, id: id)
                    Self.onMain { self.reopen(app, version) }
                } catch { Self.onMain { self.fail("\(error)") } }
            }
            Self.onMain {
                self.watching = task.observe(\.countOfBytesReceived) { task, _ in
                    if max(task.countOfBytesReceived, task.countOfBytesExpectedToReceive) > Self.limit { return task.cancel() }
                    let share = task.countOfBytesExpectedToReceive > 0 ? Double(task.countOfBytesReceived) / Double(task.countOfBytesExpectedToReceive) : 0
                    Self.onMain { if case .downloading = self.step { self.step = .downloading(min(1, share)) } }
                }
                task.resume()
            }
        }.resume()
    }

    private nonisolated static func onMain(_ work: @escaping @MainActor () -> Void) {
        DispatchQueue.main.async { MainActor.assumeIsolated { work() } }
    }

    private func fail(_ why: String) {
        SnowLog.write("update failed: \(why)")
        watching = nil
        step = .failed
    }

    /// Waits for this copy to quit, then opens the new one.
    private func reopen(_ app: URL, _ version: String) {
        SnowLog.write("installed \(version), reopening")
        UserDefaults.standard.set(version, forKey: "updatedTo")
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "n=0; while /bin/kill -0 \"$1\" 2>/dev/null && [ $n -lt 100 ]; do /bin/sleep 0.1; n=$((n+1)); done; exec /usr/bin/open \"$2\"",
                       "sh", String(ProcessInfo.processInfo.processIdentifier), app.path]
        do { try p.run() } catch { return SnowLog.write("couldn't reopen") } // the new one is in place for next time
        NSApp.terminate(nil)
    }

    /// The version it has just been updated to, once.
    static func justUpdated() -> String? {
        let d = UserDefaults.standard, v = d.string(forKey: "updatedTo")
        d.removeObject(forKey: "updatedTo")
        return v == Updates.current ? v : nil
    }

    // MARK: Checking and installing

    enum Problem: Error { case notOurs, wontOpen, notThisApp, wrongVersion, damaged, needsNewerMacOS }

    /// Signed with our key, and as this very version: an old release can't be passed off as a new one.
    nonisolated static func isOurs(_ dmg: Data, signature: String, version: String, key: String = Updater.key) -> Bool {
        guard let k = Data(base64Encoded: key), let key = try? Curve25519.Signing.PublicKey(rawRepresentation: k),
              let s = Data(base64Encoded: signature.trimmingCharacters(in: .whitespacesAndNewlines)) else { return false }
        let hash = SHA256.hash(data: dmg).map { String(format: "%02x", $0) }.joined()
        return key.isValidSignature(s, for: Data("Desktop Snow \(version) \(hash)".utf8))
    }

    nonisolated static func install(_ dmg: URL, signature: String, version: String, over app: URL, current: String, id: String, key: String = Updater.key) throws {
        let files = FileManager.default
        // Next to the app, on the same disk, so the swap is a single step.
        let work = try files.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: app, create: true)
        defer { try? files.removeItem(at: work) }
        let image = work.appendingPathComponent("update.dmg"), disk = work.appendingPathComponent("disk"), new = work.appendingPathComponent("Desktop Snow.app")
        try files.moveItem(at: dmg, to: image)
        guard isOurs(try Data(contentsOf: image), signature: signature, version: version, key: key) else { throw Problem.notOurs }

        try files.createDirectory(at: disk, withIntermediateDirectories: true)
        guard run("/usr/bin/hdiutil", "attach", "-quiet", "-readonly", "-nobrowse", "-noautoopen", "-mountpoint", disk.path, image.path) else { throw Problem.wontOpen }
        defer { if !run("/usr/bin/hdiutil", "detach", "-quiet", disk.path) { _ = run("/usr/bin/hdiutil", "detach", "-quiet", "-force", disk.path) } }
        try files.copyItem(at: disk.appendingPathComponent("Desktop Snow.app"), to: new)

        guard let info = NSDictionary(contentsOf: new.appendingPathComponent("Contents/Info.plist")), info["CFBundleIdentifier"] as? String == id else { throw Problem.notThisApp }
        guard info["CFBundleShortVersionString"] as? String == version, Updates.isNewer(version, than: current) else { throw Problem.wrongVersion }
        let os = ProcessInfo.processInfo.operatingSystemVersion
        if let least = info["LSMinimumSystemVersion"] as? String, Updates.isNewer(least, than: "\(os.majorVersion).\(os.minorVersion).\(os.patchVersion)") { throw Problem.needsNewerMacOS }
        var code: SecStaticCode?
        guard SecStaticCodeCreateWithPath(new as CFURL, [], &code) == errSecSuccess, let code,
              SecStaticCodeCheckValidity(code, SecCSFlags(rawValue: kSecCSStrictValidate | kSecCSCheckAllArchitectures), nil) == errSecSuccess else { throw Problem.damaged }

        _ = try files.replaceItemAt(app, withItemAt: new)
    }

    private nonisolated static func run(_ tool: String, _ arguments: String...) -> Bool {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = arguments
        (p.standardInput, p.standardOutput, p.standardError) = (FileHandle.nullDevice, FileHandle.nullDevice, FileHandle.nullDevice)
        guard (try? p.run()) != nil else { return false }
        p.waitUntilExit()
        return p.terminationStatus == 0
    }
}
