import Foundation
import NetworkExtension

/// Points the Mac's DNS at CleanBrowsing's Adult Filter over DNS-over-HTTPS. It blocks adult domains and
/// forces SafeSearch on Google, Bing, DuckDuckGo and YouTube, so explicit results and images don't show
/// up in search at all. The content filter blocks other DNS-over-HTTPS resolvers, so browsers can't get round it.
@MainActor
enum SafeDNS {
    static let servers = ["185.228.168.10", "185.228.169.11", "2a0d:2a00:1::1", "2a0d:2a00:2::1"]
    static let url = URL(string: "https://doh.cleanbrowsing.org/doh/adult-filter/")!

    static func setEnabled(_ on: Bool, done: @escaping (Bool, String?) -> Void) {
        let m = NEDNSSettingsManager.shared()
        m.loadFromPreferences { _ in
            if on {
                let s = NEDNSOverHTTPSSettings(servers: servers)
                s.serverURL = url
                m.dnsSettings = s
                m.localizedDescription = "Hustle Blocker SafeSearch"
            } else if m.dnsSettings == nil {
                Task { @MainActor in done(false, nil) }
                return
            }
            let save: () -> Void = {
                m.saveToPreferences { err in
                    Task { @MainActor in done(on && err == nil && m.isEnabled, err?.localizedDescription) }
                }
            }
            if on { save() }
            else { m.removeFromPreferences { _ in Task { @MainActor in done(false, nil) } } }
        }
    }

    static func isEnabled(_ done: @escaping (Bool) -> Void) {
        NEDNSSettingsManager.shared().loadFromPreferences { _ in
            let on = NEDNSSettingsManager.shared().isEnabled
            Task { @MainActor in done(on) }
        }
    }
}
