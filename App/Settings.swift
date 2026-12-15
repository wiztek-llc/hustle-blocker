import Foundation

/// User settings shared with the filter: extra gated sites and the commitment lock.
enum Settings {
    private static let customKey = "customSites"
    private static let lockKey = "lockUntil"

    /// Extra domains the user added, each soft-blocked behind the AI gate. The domain is also its site name.
    static var customSites: [String] {
        get { SharedConfig.defaults.stringArray(forKey: customKey) ?? [] }
        set { SharedConfig.defaults.set(Array(Set(newValue.map(normalize).filter { !$0.isEmpty })).sorted(), forKey: customKey) }
    }

    static func addSite(_ raw: String) { customSites = customSites + [raw] }

    /// Removing a site is refused while locked.
    @discardableResult
    static func removeSite(_ site: String) -> Bool {
        guard !isLocked else { return false }
        customSites = customSites.filter { $0 != site }
        return true
    }

    static func normalize(_ raw: String) -> String {
        var s = raw.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        if let u = URL(string: s.contains("://") ? s : "https://" + s), let h = u.host { s = h }
        if s.hasPrefix("www.") { s.removeFirst(4) }
        return s
    }

    static var lockUntil: Date? {
        let t = SharedConfig.defaults.double(forKey: lockKey)
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }

    static var isLocked: Bool { (lockUntil ?? .distantPast) > Date() }

    /// A lock can only be started or made longer, never shortened.
    static func lock(days: Int) {
        let target = Date().addingTimeInterval(Double(days) * 86400)
        if let cur = lockUntil, cur > target { return }
        SharedConfig.defaults.set(target.timeIntervalSince1970, forKey: lockKey)
    }
}
