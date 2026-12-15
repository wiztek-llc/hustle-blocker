import NetworkExtension
import Foundation

/// The content filter. Adult domains are always dropped. Gated social domains are dropped
/// unless the app has sent an active pass for that site.
final class FilterDataProvider: NEFilterDataProvider {
    private var adult: Set<String> = []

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
        guard let host = Self.host(of: flow) else { return .allow() }
        if DomainMatch.suffixes(of: host).contains(where: { adult.contains($0) }) { return .drop() }
        if let site = FilterState.shared.socialSite(for: host) {
            if FilterState.shared.hasPass(for: site) { return .allow() }
            FilterState.shared.noteBlocked(site)
            return .drop()
        }
        return .allow()
    }

    private static func host(of flow: NEFilterFlow) -> String? {
        if let h = flow.url?.host, !h.isEmpty { return h }
        if let socket = flow as? NEFilterSocketFlow {
            if let h = socket.remoteHostname, !h.isEmpty { return h }
        }
        return nil
    }
}
