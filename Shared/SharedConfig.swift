import Foundation

/// State shared between the app and the filter extension through the App Group.
enum SharedConfig {
    static let appGroup = "group.com.wiztek.hustleblocker"
    static var defaults: UserDefaults { UserDefaults(suiteName: appGroup) ?? .standard }

    /// Social sites that get the soft, AI-gated block.
    static let socialDomains: [String: String] = [
        "instagram.com": "Instagram", "cdninstagram.com": "Instagram",
        "facebook.com": "Facebook", "fbcdn.net": "Facebook", "messenger.com": "Facebook",
        "tiktok.com": "TikTok", "tiktokcdn.com": "TikTok", "tiktokv.com": "TikTok",
        "twitter.com": "X", "x.com": "X", "twimg.com": "X",
        "reddit.com": "Reddit", "redd.it": "Reddit", "redditmedia.com": "Reddit",
        "youtube.com": "YouTube", "youtu.be": "YouTube", "googlevideo.com": "YouTube", "ytimg.com": "YouTube",
        "snapchat.com": "Snapchat", "threads.net": "Threads", "pinterest.com": "Pinterest",
        "twitch.tv": "Twitch", "linkedin.com": "LinkedIn",
    ]

    /// Every site name the gate can open: the built-in ones plus the user's own.
    static var allSites: [String] { (Set(socialDomains.values).union(Settings.customSites)).sorted() }
}

enum DomainMatch {
    /// Returns every suffix of a host: "a.b.c.com" -> ["a.b.c.com","b.c.com","c.com"].
    static func suffixes(of host: String) -> [String] {
        let parts = host.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ".")).split(separator: ".")
        guard parts.count >= 2 else { return [host.lowercased()] }
        return (0..<(parts.count - 1)).map { parts[$0...].joined(separator: ".") }
    }

    static func socialSite(for host: String) -> String? {
        let custom = Set(Settings.customSites)
        for s in suffixes(of: host) {
            if let site = SharedConfig.socialDomains[s] { return site }
            if custom.contains(s) { return s }
        }
        return nil
    }
}
