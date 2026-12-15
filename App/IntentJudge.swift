import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

struct Verdict {
    var granted: Bool
    var minutes: Int
    var reason: String
}

/// Decides whether a stated intent earns a pass. Uses Apple's on-device model when the
/// Mac has it (macOS 26+, Apple Intelligence on), and a strict rule-based judge otherwise.
struct IntentJudge {
    static let instructions = """
    You are the gatekeeper of a focus app. The user wants to open a social media site.
    Grant a short pass only for a specific, concrete task (reply to a named person, post a
    specific thing, look up one specific item). Deny vague or browsing intents such as
    "just checking", "bored", "scroll", "see what's new". Passes are 2 to 15 minutes: give
    the shortest time the task really needs. If the user asked many times recently, be stricter.
    """

    func judge(intent: String, site: String, recent: [PassRequest]) async -> Verdict {
        let provider = AIProvider.current
        if provider != .onDevice, let key = KeyStore.get(provider), !key.isEmpty {
            if let v = try? await CloudJudge(provider: provider, key: key).judge(prompt: Self.prompt(intent: intent, site: site, recent: recent), instructions: Self.instructions) { return v }
        }
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *), SystemLanguageModel.default.isAvailable {
            if let v = try? await modelJudge(intent: intent, site: site, recent: recent) { return v }
        }
        #endif
        return ruleJudge(intent: intent, site: site, recent: recent)
    }

    #if canImport(FoundationModels)
    @available(macOS 26.0, *)
    @Generable
    struct ModelVerdict {
        @Guide(description: "true only if the intent is a specific, concrete task")
        var grant: Bool
        @Guide(description: "minutes of access, 2 to 15", .range(2...15))
        var minutes: Int
        @Guide(description: "one short sentence to the user explaining the decision")
        var reason: String
    }

    @available(macOS 26.0, *)
    private func modelJudge(intent: String, site: String, recent: [PassRequest]) async throws -> Verdict {
        let session = LanguageModelSession(instructions: Self.instructions)
        let r = try await session.respond(to: Self.prompt(intent: intent, site: site, recent: recent), generating: ModelVerdict.self)
        let v = r.content
        return Verdict(granted: v.grant, minutes: min(max(v.minutes, 2), 15), reason: v.reason)
    }
    #endif

    static func prompt(intent: String, site: String, recent: [PassRequest]) -> String {
        let history = recent.prefix(5).map { "- \($0.site): \"\($0.intent)\" (\($0.granted ? "granted" : "denied"))" }.joined(separator: "\n")
        return "Site: \(site)\nIntent: \"\(intent)\"\nRecent requests:\n\(history.isEmpty ? "none" : history)"
    }

    func ruleJudge(intent: String, site: String, recent: [PassRequest]) -> Verdict {
        let t = intent.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)
        let words = t.split(whereSeparator: { !$0.isLetter && !$0.isNumber })
        let vague = ["just", "check", "checking", "bored", "scroll", "browse", "browsing", "nothing", "whatever", "see what", "feed", "fyp", "for you", "idk", "chill", "relax"]
        if words.count < 4 { return Verdict(granted: false, minutes: 0, reason: "Tell me exactly what you need to do there.") }
        if vague.contains(where: { t.contains($0) }) && !t.contains("message") && !t.contains("reply") {
            return Verdict(granted: false, minutes: 0, reason: "That sounds like browsing. Name one specific task.") }
        let recentGrants = recent.filter { $0.granted && $0.date > Date().addingTimeInterval(-3600) }.count
        if recentGrants >= 4 { return Verdict(granted: false, minutes: 0, reason: "That's \(recentGrants) passes this hour. Take a break first.") }
        let quick = ["reply", "message", "dm", "respond", "send", "answer"]
        let minutes = quick.contains(where: { t.contains($0) }) ? 5 : 10
        return Verdict(granted: true, minutes: max(2, minutes - recentGrants * 2), reason: "OK, \(minutes) minutes for that. Stay on task.")
    }
}
