import Foundation

/// One line in the log of every request, granted or not.
struct PassRequest: Codable, Identifiable {
    var id = UUID()
    var site: String
    var intent: String
    var date: Date
    var granted: Bool
    var minutes: Int
    var reason: String
}

enum PassStore {
    private static let passesKey = "passes"
    private static let logKey = "requestLog"

    static func passes() -> [Pass] {
        guard let d = SharedConfig.defaults.data(forKey: passesKey),
              let p = try? JSONDecoder().decode([Pass].self, from: d) else { return [] }
        return p
    }

    static func activePass(for site: String) -> Pass? {
        passes().first { $0.site == site && $0.isActive }
    }

    static func grant(site: String, intent: String, minutes: Int, isBreak: Bool = false) {
        var p = passes().filter { $0.isActive && $0.site != site }
        let now = Date()
        var pass = Pass(site: site, intent: intent, granted: now, expires: now.addingTimeInterval(Double(minutes) * 60))
        if isBreak { pass.isBreak = true }
        p.append(pass)
        save(p)
    }

    /// Lets one page through on the active pass, after the robot agreed it serves the goal.
    static func allowURL(_ key: String, site: String) {
        var p = passes()
        guard let i = p.firstIndex(where: { $0.site == site && $0.isActive }) else { return }
        p[i].allowedURLs = (p[i].allowedURLs ?? []) + [key]
        save(p)
    }

    static func revokeAll() { save([]) }

    private static func save(_ p: [Pass]) {
        if let d = try? JSONEncoder().encode(p) { SharedConfig.defaults.set(d, forKey: passesKey) }
    }

    static func log() -> [PassRequest] {
        guard let d = SharedConfig.defaults.data(forKey: logKey),
              let l = try? JSONDecoder().decode([PassRequest].self, from: d) else { return [] }
        return l
    }

    static func append(_ r: PassRequest) {
        var l = log(); l.insert(r, at: 0); l = Array(l.prefix(500))
        if let d = try? JSONEncoder().encode(l) { SharedConfig.defaults.set(d, forKey: logKey) }
    }

}
