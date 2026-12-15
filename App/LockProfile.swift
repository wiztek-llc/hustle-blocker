import Foundation
import AppKit

/// Builds a configuration profile that turns on Hustle Blocker's content filter and can only be
/// removed with a password. The password is sealed in a time capsule first, then forgotten.
enum LockProfile {
    /// Your Apple Developer Team ID, needed so macOS trusts the filter in the profile.
    static let teamID = Bundle.main.object(forInfoDictionaryKey: "HBTeamID") as? String ?? "TEAMID"

    static func mobileconfig(removalPassword: String) -> Data {
        let filter: [String: Any] = [
            "PayloadType": "com.apple.webcontent-filter",
            "PayloadIdentifier": "com.wiztek.hustleblocker.profile.filter",
            "PayloadUUID": UUID().uuidString, "PayloadVersion": 1,
            "PayloadDisplayName": "Hustle Blocker filter",
            "FilterType": "Plugin",
            "UserDefinedName": "Hustle Blocker",
            "PluginBundleID": "com.wiztek.hustleblocker",
            "FilterDataProviderBundleIdentifier": "com.wiztek.hustleblocker.filter",
            "FilterDataProviderDesignatedRequirement":
                "identifier \"com.wiztek.hustleblocker.filter\" and anchor apple generic and certificate leaf[subject.OU] = \"\(teamID)\"",
            "FilterSockets": true, "FilterPackets": false, "FilterBrowsers": false,
            "FilterGrade": "firewall",
        ]
        let removal: [String: Any] = [
            "PayloadType": "com.apple.profileRemovalPassword",
            "PayloadIdentifier": "com.wiztek.hustleblocker.profile.removal",
            "PayloadUUID": UUID().uuidString, "PayloadVersion": 1,
            "RemovalPassword": removalPassword,
        ]
        let root: [String: Any] = [
            "PayloadType": "Configuration", "PayloadVersion": 1,
            "PayloadIdentifier": "com.wiztek.hustleblocker.profile",
            "PayloadUUID": UUID().uuidString,
            "PayloadDisplayName": "Hustle Blocker Lock",
            "PayloadDescription": "Keeps Hustle Blocker on. Removal needs a password sealed in a time capsule.",
            "PayloadOrganization": "Hustle Blocker",
            "PayloadScope": "System",
            "PayloadContent": [filter, removal],
        ]
        return (try? PropertyListSerialization.data(fromPropertyList: root, format: .xml, options: 0)) ?? Data()
    }

    /// Seal first, and only if sealing worked write and open the profile. The password never leaves this function.
    @MainActor
    static func createAndInstall(days: Int) async throws -> TimeCapsule.Sealed {
        var password = TimeCapsule.randomPassword()
        defer { password = String(repeating: "0", count: password.count) }
        let unlock = Date().addingTimeInterval(Double(days) * 86400)
        let sealed = try await TimeCapsule.shared.seal(password, until: unlock)
        TimeCapsule.stored = sealed
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("HustleBlocker-Lock.mobileconfig")
        try mobileconfig(removalPassword: password).write(to: url, options: .atomic)
        NSWorkspace.shared.open(url)   // macOS asks to review it in System Settings > Profiles
        Settings.lock(days: days)
        return sealed
    }
}
