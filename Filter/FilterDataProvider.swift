import NetworkExtension
import Foundation
import Security

/// The content filter. Adult domains are always dropped. Gated social domains are dropped
/// unless the app has sent an active pass for that site.
final class FilterDataProvider: NEFilterDataProvider {
    private var adult: Set<String> = []

    /// Encrypted-DNS resolvers browsers use on their own. Blocking them makes Chrome, Firefox and Edge
    /// fall back to the Mac's DNS, which is the SafeSearch resolver. CleanBrowsing itself stays allowed.
    private static let otherResolvers: Set<String> = [
        "dns.google", "dns.google.com", "8888.google", "cloudflare-dns.com", "mozilla.cloudflare-dns.com",
        "chrome.cloudflare-dns.com", "one.one.one.one", "1dot1dot1dot1.cloudflare-dns.com", "security.cloudflare-dns.com",
        "family.cloudflare-dns.com", "dns.quad9.net", "dns9.quad9.net", "dns10.quad9.net", "dns11.quad9.net",
        "doh.opendns.com", "doh.familyshield.opendns.com", "dns.nextdns.io", "doh.dns.sb", "dns.adguard.com",
        "dns.adguard-dns.com", "unfiltered.adguard-dns.com", "doh.mullvad.net", "dns.mullvad.net", "dns.controld.com",
        "freedns.controld.com", "doh.applied-privacy.net", "dns.alidns.com", "doh.pub", "dns.twnic.tw",
        "chromium.dns.nextdns.io", "doh.xfinity.com", "doh.cox.net", "dns.brahma.world", "dns.switch.ch",
        "use-application-dns.net",
    ]
    private static let resolverIPs: Set<String> = [
        "8.8.8.8", "8.8.4.4", "1.1.1.1", "1.0.0.1", "1.1.1.2", "1.0.0.2", "1.1.1.3", "1.0.0.3", "9.9.9.9",
        "149.112.112.112", "208.67.222.222", "208.67.220.220", "94.140.14.14", "94.140.15.15", "45.90.28.0", "45.90.30.0",
        "2001:4860:4860::8888", "2001:4860:4860::8844", "2606:4700:4700::1111", "2606:4700:4700::1001",
    ]

    override func startFilter(completionHandler: @escaping (Error?) -> Void) {
        if let url = Bundle.main.url(forResource: "adult-domains", withExtension: "txt"),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            adult = Set(text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
                .filter { !$0.isEmpty && !$0.hasPrefix("#") })
        }
        FilterState.shared.setAdultCount(adult.count)
        apply(NEFilterSettings(rules: [], defaultAction: .filterData)) { completionHandler($0) }
    }

    override func stopFilter(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        completionHandler()
    }

    override func handleNewFlow(_ flow: NEFilterFlow) -> NEFilterNewFlowVerdict {
        // DNS-over-TLS goes out on port 853 to any resolver: always blocked.
        if let sock = flow as? NEFilterSocketFlow, let ep = sock.remoteEndpoint as? NWHostEndpoint {
            if ep.port == "853" { return .drop() }
            if ep.port == "443", Self.resolverIPs.contains(ep.hostname) { return .drop() }
        }
        guard let host = Self.host(of: flow) else { return .allow() }
        if DomainMatch.suffixes(of: host).contains(where: { Self.otherResolvers.contains($0) }) { return .drop() }
        if DomainMatch.suffixes(of: host).contains(where: { adult.contains($0) }) { return .drop() }
        if let site = FilterState.shared.socialSite(for: host) {
            if FilterState.shared.allows(site: site, app: Self.signingID(flow.sourceAppAuditToken)) { return .allow() }
            FilterState.shared.noteBlocked(site)
            return .drop()
        }
        return .allow()
    }

    /// The code-signing identifier of the app that opened the flow, like com.google.Chrome.helper.
    /// (NEFilterFlow.sourceAppIdentifier is iOS-only; on macOS the audit token is the way.)
    private static var idCache: [Data: String] = [:]
    private static let idLock = NSLock()
    static func signingID(_ token: Data?) -> String? {
        guard let token else { return nil }
        idLock.lock(); if let c = idCache[token] { idLock.unlock(); return c }; idLock.unlock()
        var code: SecCode?
        guard SecCodeCopyGuestWithAttributes(nil, [kSecGuestAttributeAudit: token] as CFDictionary, [], &code) == errSecSuccess,
              let code else { return nil }
        var sc: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &sc) == errSecSuccess, let sc else { return nil }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(sc, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let d = info as? [String: Any], let id = d[kSecCodeInfoIdentifier as String] as? String else { return nil }
        idLock.lock(); if idCache.count > 500 { idCache.removeAll() }; idCache[token] = id; idLock.unlock()
        return id
    }

    private static func host(of flow: NEFilterFlow) -> String? {
        if let h = flow.url?.host, !h.isEmpty { return h }
        if let socket = flow as? NEFilterSocketFlow {
            if let h = socket.remoteHostname, !h.isEmpty { return h }
        }
        return nil
    }
}
