import Foundation

/// The filter's own copy of the config, kept in memory and saved so it survives a restart.
final class FilterState: @unchecked Sendable {
    static let shared = FilterState()
    private let lock = NSLock()
    private var config: FilterConfig
    private var custom: Set<String>
    private(set) var report = FilterReport()

    private init() {
        if let d = UserDefaults.standard.data(forKey: "config"), let c = try? JSONDecoder().decode(FilterConfig.self, from: d) {
            config = c
        } else { config = FilterConfig() }
        custom = Set(config.customSites)
    }

    func update(_ c: FilterConfig) {
        lock.lock(); config = c; custom = Set(c.customSites); lock.unlock()
        if let d = try? JSONEncoder().encode(c) { UserDefaults.standard.set(d, forKey: "config") }
    }

    func socialSite(for host: String) -> String? {
        lock.lock(); let c = custom; lock.unlock()
        return DomainMatch.socialSite(for: host, custom: c)
    }

    func hasPass(for site: String) -> Bool {
        lock.lock(); defer { lock.unlock() }
        let now = Date()
        return config.passes.contains { $0.site == site && $0.expires > now }
    }

    func noteBlocked(_ site: String) {
        lock.lock(); report.lastBlockedSite = site; report.lastBlockedAt = Date(); lock.unlock()
    }

    func setAdultCount(_ n: Int) { lock.lock(); report.adultDomains = n; lock.unlock() }

    func currentReport() -> FilterReport { lock.lock(); defer { lock.unlock() }; return report }
}

final class IPCServer: NSObject, NSXPCListenerDelegate, FilterXPC {
    static let shared = IPCServer()
    private var listener: NSXPCListener?

    func start() {
        let name = (Bundle.main.object(forInfoDictionaryKey: "NetworkExtension") as? [String: Any])?["NEMachServiceName"] as? String
            ?? FilterIDs.machService
        let l = NSXPCListener(machServiceName: name)
        l.delegate = self
        l.resume()
        listener = l
    }

    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection c: NSXPCConnection) -> Bool {
        c.exportedInterface = NSXPCInterface(with: FilterXPC.self)
        c.exportedObject = self
        c.resume()
        return true
    }

    func sync(_ config: Data, reply: @escaping (Data) -> Void) {
        if let c = try? JSONDecoder().decode(FilterConfig.self, from: config) { FilterState.shared.update(c) }
        reply((try? JSONEncoder().encode(FilterState.shared.currentReport())) ?? Data())
    }
}
