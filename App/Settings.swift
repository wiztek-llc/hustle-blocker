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

    /// Built-in sites behind the robot. None until the user picks them.
    static var enabledSites: [String] {
        get { SharedConfig.defaults.stringArray(forKey: "enabledSites") ?? [] }
        set { SharedConfig.defaults.set(Array(Set(newValue)).sorted(), forKey: "enabledSites") }
    }

    /// Turning a site on always works. Turning one off is refused while locked.
    @discardableResult
    static func setSite(_ site: String, on: Bool) -> Bool {
        if on { enabledSites = enabledSites + [site]; return true }
        guard !isLocked else { return false }
        enabledSites = enabledSites.filter { $0 != site }
        return true
    }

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

    // MARK: Break allowance: minutes a day for anything, no reason needed.

    static var breakMinutesPerDay: Int {
        get { (SharedConfig.defaults.object(forKey: "breakPerDay") as? Int) ?? 45 }
        set {
            // While locked the allowance can only go down.
            if isLocked && newValue > breakMinutesPerDay { return }
            SharedConfig.defaults.set(min(max(newValue, 0), 240), forKey: "breakPerDay")
        }
    }

    private static var today: String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; return f.string(from: Date())
    }

    static var breakUsedToday: Int {
        SharedConfig.defaults.string(forKey: "breakDay") == today ? SharedConfig.defaults.integer(forKey: "breakUsed") : 0
    }

    static var breakLeftToday: Int { max(0, breakMinutesPerDay - breakUsedToday) }

    static func useBreak(_ minutes: Int) {
        SharedConfig.defaults.set(today, forKey: "breakDay")
        SharedConfig.defaults.set(breakUsedToday + minutes, forKey: "breakUsed")
    }
}
