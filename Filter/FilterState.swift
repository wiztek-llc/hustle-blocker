import Foundation

/// The filter's own copy of the config, kept in memory and saved so it survives a restart.
final class FilterState: @unchecked Sendable {
    static let shared = FilterState()
    private let lock = NSLock()
    private var config: FilterConfig
    private var custom: Set<String>
    private var enabled: Set<String>
    private(set) var report = FilterReport()

    private init() {
        if let d = UserDefaults.standard.data(forKey: "config"), let c = try? JSONDecoder().decode(FilterConfig.self, from: d) {
            config = c
        } else { config = FilterConfig() }
        custom = Set(config.customSites)
        enabled = Set(config.enabledSites ?? [])
    }

    func update(_ c: FilterConfig) {
        lock.lock(); config = c; custom = Set(c.customSites); enabled = Set(c.enabledSites ?? []); lock.unlock()
        if let d = try? JSONEncoder().encode(c) { UserDefaults.standard.set(d, forKey: "config") }
    }

    func socialSite(for host: String) -> String? {
        lock.lock(); let c = custom; let e = enabled; lock.unlock()
        return DomainMatch.socialSite(for: host, enabled: e, custom: c)
    }

    /// A gated site opens only on an active pass. Once the Chrome extension has connected, it also has to be
    /// Chrome asking and the extension has to be alive, so the robot's page checks can't be skipped.
    func allows(site: String, app: String?) -> Bool {
        lock.lock(); defer { lock.unlock() }
        let now = Date()
        guard config.passes.contains(where: { $0.site == site && $0.expires > now }) else { return false }
        if config.requireExtension == true {
            guard let seen = config.extensionSeen, now.timeIntervalSince(seen) < 120 else { return false }
            guard let app, app.contains("com.google.Chrome") else { return false }
        }
        return true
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
