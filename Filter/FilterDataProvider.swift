import NetworkExtension
import Foundation

/// The content filter. Adult domains are always dropped. Social domains are dropped
/// unless the user holds an active pass from the AI gate.
final class FilterDataProvider: NEFilterDataProvider {
    private var adult: Set<String> = []

    override func startFilter(completionHandler: @escaping (Error?) -> Void) {
        if let url = Bundle.main.url(forResource: "adult-domains", withExtension: "txt"),
           let text = try? String(contentsOf: url, encoding: .utf8) {
            adult = Set(text.split(whereSeparator: \.isNewline).map { $0.trimmingCharacters(in: .whitespaces).lowercased() }.filter { !$0.isEmpty && !$0.hasPrefix("#") })
        }
        let settings = NEFilterSettings(rules: [], defaultAction: .filterData)
        apply(settings) { completionHandler($0) }
    }

    override func stopFilter(with reason: NEProviderStopReason, completionHandler: @escaping () -> Void) {
        completionHandler()
    }

    override func handleNewFlow(_ flow: NEFilterFlow) -> NEFilterNewFlowVerdict {
        guard let host = Self.host(of: flow) else { return .allow() }
        let suffixes = DomainMatch.suffixes(of: host)
        if suffixes.contains(where: { adult.contains($0) }) { return .drop() }
        if let site = DomainMatch.socialSite(for: host) {
            if PassStore.activePass(for: site) != nil { return .allow() }
            PassStore.noteBlocked(site: site)
            return .drop()
        }
        return .allow()
    }

    private static func host(of flow: NEFilterFlow) -> String? {
        if let h = flow.url?.host, !h.isEmpty { return h }
        if let socket = flow as? NEFilterSocketFlow, let h = socket.remoteHostname, !h.isEmpty { return h }
        return nil
    }
}
