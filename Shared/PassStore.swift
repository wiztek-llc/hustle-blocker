import Foundation

/// A scoped, time-limited pass for one social site, granted by the AI gate.
struct Pass: Codable, Identifiable, Equatable {
    var id = UUID()
    var site: String
    var intent: String
    var granted: Date
    var expires: Date
    var isActive: Bool { expires > Date() }
}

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
    private static let blockedKey = "lastBlockedSite"

    static func passes() -> [Pass] {
        guard let d = SharedConfig.defaults.data(forKey: passesKey),
              let p = try? JSONDecoder().decode([Pass].self, from: d) else { return [] }
        return p
    }

    static func activePass(for site: String) -> Pass? {
        passes().first { $0.site == site && $0.isActive }
    }

    static func grant(site: String, intent: String, minutes: Int) {
        var p = passes().filter { $0.isActive }
        let now = Date()
        p.append(Pass(site: site, intent: intent, granted: now, expires: now.addingTimeInterval(Double(minutes) * 60)))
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

    /// The filter writes the last social site it stopped, so the app can open the gate for it.
    static func noteBlocked(site: String) {
        SharedConfig.defaults.set(["site": site, "at": Date().timeIntervalSince1970], forKey: blockedKey)
    }

    static func lastBlocked() -> (site: String, at: Date)? {
        guard let d = SharedConfig.defaults.dictionary(forKey: blockedKey),
              let s = d["site"] as? String, let t = d["at"] as? Double else { return nil }
        return (s, Date(timeIntervalSince1970: t))
    }
}
