import Foundation

enum SharedConfig {
    static var defaults: UserDefaults { .standard }

    /// Social sites that get the soft, AI-gated block.
    static let socialDomains: [String: String] = [
        "instagram.com": "Instagram", "cdninstagram.com": "Instagram",
        "facebook.com": "Facebook", "fbcdn.net": "Facebook", "messenger.com": "Facebook",
        "tiktok.com": "TikTok", "tiktokcdn.com": "TikTok", "tiktokv.com": "TikTok",
        "twitter.com": "X", "x.com": "X", "twimg.com": "X",
        "reddit.com": "Reddit", "redd.it": "Reddit", "redditmedia.com": "Reddit", "redditstatic.com": "Reddit",
        "youtube.com": "YouTube", "youtu.be": "YouTube", "googlevideo.com": "YouTube", "ytimg.com": "YouTube",
        "snapchat.com": "Snapchat", "threads.net": "Threads", "threads.com": "Threads", "pinterest.com": "Pinterest",
        "twitch.tv": "Twitch", "linkedin.com": "LinkedIn",
    ]

    /// Every built-in site name, like Instagram or Reddit.
    static var builtInSites: [String] { Set(socialDomains.values).sorted() }

    static func allSites(enabled: [String], custom: [String]) -> [String] { Set(enabled).union(custom).sorted() }

    static func domains(enabled: Set<String>) -> [String] { socialDomains.filter { enabled.contains($0.value) }.map(\.key) }
}

enum DomainMatch {
    /// Every suffix of a host: "a.b.c.com" -> ["a.b.c.com","b.c.com","c.com"].
    static func suffixes(of host: String) -> [String] {
        let parts = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")).split(separator: ".")
        guard parts.count >= 2 else { return [host.lowercased()] }
        return (0..<(parts.count - 1)).map { parts[$0...].joined(separator: ".") }
    }

    /// The gated site a host belongs to: only built-in sites the user switched on, and their own sites.
    static func socialSite(for host: String, enabled: Set<String>, custom: Set<String>) -> String? {
        for s in suffixes(of: host) {
            if let site = SharedConfig.socialDomains[s], enabled.contains(site) { return site }
            if custom.contains(s) { return s }
        }
        return nil
    }
}
