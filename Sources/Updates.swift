import AppKit

/// Asks GitHub about once a day whether there's a newer version. It sends
/// nothing about you, downloads nothing until you click Update, and can be
/// turned off in Options. It also asks whenever you choose Check for Updates.
@MainActor
enum Updates {
    static let page = URL(string: "https://github.com/LakshyaSingh/desktop-snow/releases/latest")!
    private static let api = URL(string: "https://api.github.com/repos/LakshyaSingh/desktop-snow/releases/latest")!
    private static var asked = Date.distantPast

    static var current: String { Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0" }

    enum Answer { case newer(String), latest, failed }

    /// Asks at most once a day, unless it's wanted `now`.
    static func check(now: Bool = false, _ answer: @escaping @MainActor (Answer) -> Void) {
        let d = UserDefaults.standard, last = d.object(forKey: "updateCheck") as? Date ?? .distantPast
        guard now || (Date().timeIntervalSince(last) > 86_400 || last > Date()) && Date().timeIntervalSince(asked) > 3600 else { return }
        asked = Date()
        var r = URLRequest(url: api, timeoutInterval: 20)
        r.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let session = URLSession(configuration: .ephemeral) // no cookies, nothing kept
        session.dataTask(with: r) { data, response, _ in
            let version = (response as? HTTPURLResponse)?.statusCode == 200 ? data.flatMap(version(in:)) : nil
            DispatchQueue.main.async { MainActor.assumeIsolated {
                guard let version else { return answer(.failed) }
                let d = UserDefaults.standard
                d.set(Date(), forKey: "updateCheck")
                d.set(version, forKey: "latestVersion")
                answer(isNewer(version, than: current) ? .newer(version) : .latest)
            } }
        }.resume()
        session.finishTasksAndInvalidate()
    }

    /// What the last check found, so the notice survives a restart.
    static var known: String? {
        UserDefaults.standard.string(forKey: "latestVersion").flatMap { isNewer($0, than: current) ? $0 : nil }
    }

    /// Digits and dots only: it's shown in the menu, so nothing else gets through.
    nonisolated static func version(in data: Data) -> String? {
        guard let j = try? JSONSerialization.jsonObject(with: data) as? [String: Any], let tag = j["tag_name"] as? String else { return nil }
        let v = tag.hasPrefix("v") ? String(tag.dropFirst()) : tag
        return v.range(of: #"^\d{1,4}(\.\d{1,4}){0,3}$"#, options: .regularExpression) == nil ? nil : v
    }

    nonisolated static func isNewer(_ a: String, than b: String) -> Bool {
        func parts(_ s: String) -> [Int] { let p = s.split(separator: ".").map { Int($0) ?? 0 }; return p + Array(repeating: 0, count: max(0, 4 - p.count)) }
        return parts(b).lexicographicallyPrecedes(parts(a))
    }
}
