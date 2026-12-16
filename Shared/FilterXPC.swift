import Foundation

/// A scoped, time-limited pass for one social site, granted by the AI gate.
struct Pass: Codable, Identifiable, Equatable {
    var id = UUID()
    var site: String
    var intent: String
    var granted: Date
    var expires: Date
    /// Pages the robot let through on this pass after an off-track check.
    var allowedURLs: [String]? = nil
    /// A break from the daily allowance: no goal, so pages aren't checked.
    var isBreak: Bool? = nil
    var isActive: Bool { expires > Date() }
}


/// What the app tells the filter: the user's extra sites and the passes in force.
struct FilterConfig: Codable {
    var customSites: [String] = []
    /// Built-in sites the user switched on (nil from an older app: none).
    var enabledSites: [String]? = nil
    var passes: [Pass] = []
    /// When the Chrome extension last checked in, and whether it ever has.
    var extensionSeen: Date? = nil
    var requireExtension: Bool? = nil
}

/// What the filter tells the app: the last gated site it stopped.
struct FilterReport: Codable {
    var lastBlockedSite: String?
    var lastBlockedAt: Date?
    var adultDomains: Int = 0
}

/// The filter is a system extension running as root, so it can't read the app's settings.
/// The app talks to it over XPC on the Mach service named in the extension's Info.plist.
@objc protocol FilterXPC {
    func sync(_ config: Data, reply: @escaping (Data) -> Void)
}

enum FilterIDs {
    static let extensionBundleID = "com.wiztek.hustleblocker.filter"
    /// "<TeamID>.com.wiztek.hustleblocker.xpc", prefixed by the shared App Group as macOS requires.
    static var machService: String {
        (Bundle.main.object(forInfoDictionaryKey: "HBMachService") as? String) ?? "com.wiztek.hustleblocker.xpc"
    }
}
