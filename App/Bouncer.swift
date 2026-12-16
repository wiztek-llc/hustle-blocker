import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

struct ChatMessage: Codable { var role: String; var text: String }
struct ChatResult: Codable { var reply: String; var decision: String; var minutes: Int; var goal: String }
struct PageCheck: Codable { var allow: Bool; var reason: String; var why: String }

/// Hustle, the robot at the door: talks the user through why they want in, then checks every page
/// they open against that goal. Cloud model if the user set a key, Apple's on-device model on macOS 26,
/// and simple rules otherwise.
struct Bouncer {
    static func chatInstructions(site: String, mode: String, goal: String?, url: String, breakLeft: Int) -> String {
        var s = """
        You are Hustle, a small friendly robot who guards distracting websites for the user. Right now you guard \(site).
        Talk like a kind, plain-spoken friend: one or two short sentences, at most one question at a time. No lectures.
        Be fair. Let them in when they have a specific, real task: researching a topic, finding an answer, replying to someone, \
        posting something they made, or watching one tutorial. Ask a follow-up if it's vague. Kindly say no to boredom, \
        scrolling, "just checking" or "see what's new", and suggest something better to do.
        When you grant, set goal to a one-line summary of the task (it is used to check every page they open) and minutes to \
        what the task really needs, 5 to 30.
        decision: ask while you still need to know more, grant to let them in, deny to say no.
        Breaks are allowed: the user has a daily break allowance with \(breakLeft) minutes left today. If they say they want \
        a break, to relax, chill or just watch something for fun, don't argue: use decision break, with minutes as long as they \
        asked for, or 15 if they didn't say, at most \(min(breakLeft, 30)). If 0 minutes are left, kindly say today's breaks \
        are used up and they reset tomorrow, and use deny.
        """
        if mode == "offtrack", let goal {
            s += "\nThey already have a pass for: \"\(goal)\". They tried to open \(url), which looked off track. Hear their reason. "
            s += "Grant only if this page really serves that goal: that lets just this page through. Otherwise deny and point them back."
        }
        return s
    }

    static func pageInstructions(site: String, goal: String) -> String {
        """
        The user has a pass for \(site) to do one thing: "\(goal)". You get the text a person reads on the page they just \
        opened: its title, headings, main text, and for a video its title, channel and description. Judge the content, not the \
        address. Be fair, not paranoid: on track means it plausibly helps with the goal, including searches, results, posts, \
        threads, videos and comments on that topic, and login, settings or messages pages when the goal needs them. Off track \
        means the content is about something unrelated, or it is an endless feed of unrelated posts or videos (trending, \
        popular, shorts, reels). If the text is too thin to tell, say on track.
        """
    }

    static func transcript(_ m: [ChatMessage]) -> String {
        m.map { ($0.role == "user" ? "User: " : "Hustle: ") + $0.text }.joined(separator: "\n") + "\nHustle:"
    }

    func chat(site: String, mode: String, goal: String?, url: String, breakLeft: Int, messages: [ChatMessage]) async -> ChatResult {
        let sys = Self.chatInstructions(site: site, mode: mode, goal: goal, url: url, breakLeft: breakLeft)
        let user = Self.transcript(messages)
        let provider = AIProvider.current
        if provider != .onDevice, let key = KeyStore.get(provider), !key.isEmpty,
           let o = try? await CloudJudge(provider: provider, key: key).ask(
               system: sys + "\nAnswer with only JSON: {\"reply\": string, \"decision\": \"ask\" or \"grant\" or \"break\" or \"deny\", \"minutes\": int, \"goal\": string}.",
               user: user) {
            return ChatResult(reply: (o["reply"] as? String) ?? "Tell me a bit more?",
                              decision: (o["decision"] as? String) ?? "ask",
                              minutes: min(max((o["minutes"] as? Int) ?? 10, 1), 30),
                              goal: (o["goal"] as? String) ?? "")
        }
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *), SystemLanguageModel.default.isAvailable,
           let r = try? await modelChat(sys: sys, user: user) {
            return r
        }
        #endif
        return ruleChat(site: site, mode: mode, breakLeft: breakLeft, messages: messages)
    }

    func check(url: String, title: String, text: String, site: String, goal: String) async -> PageCheck {
        let sys = Self.pageInstructions(site: site, goal: goal)
        let user = "Title: \(title)\n\(text.prefix(3000))"
        let provider = AIProvider.current
        if provider != .onDevice, let key = KeyStore.get(provider), !key.isEmpty,
           let o = try? await CloudJudge(provider: provider, key: key).ask(
               system: sys + "\nAnswer with only JSON: {\"onTrack\": bool, \"reason\": string}.", user: user, maxTokens: 120),
           let on = o["onTrack"] as? Bool {
            return PageCheck(allow: on, reason: on ? "" : "offtrack", why: (o["reason"] as? String) ?? "")
        }
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *), SystemLanguageModel.default.isAvailable,
           let r = try? await modelCheck(sys: sys, user: user) {
            return r
        }
        #endif
        // No AI: allow unless it's a known feed page, or the text shares no word with the goal on a feed-like page.
        if Self.isFeed(url) { return PageCheck(allow: false, reason: "offtrack", why: "That's a feed, not your task.") }
        return PageCheck(allow: true, reason: "", why: "")
    }

    /// Feeds and endless-scroll pages, used when no AI is available.
    static func isFeed(_ s: String) -> Bool {
        guard let u = URL(string: s) else { return false }
        let p = u.path.lowercased()
        if p.isEmpty || p == "/" { return false }
        let feeds = ["/r/popular", "/r/all", "/best", "/hot", "/rising", "/explore", "/reels", "/reel", "/shorts",
                     "/foryou", "/i/trending", "/trending", "/feed/trending"]
        return feeds.contains { f in f.hasSuffix("/") ? p.hasPrefix(f) : (p == f || p.hasPrefix(f + "/")) }
    }

    private func ruleChat(site: String, mode: String, breakLeft: Int, messages: [ChatMessage]) -> ChatResult {
        let last = messages.last(where: { $0.role == "user" })?.text ?? ""
        let l = last.lowercased()
        if mode == "enter", ["break", "relax", "chill", "rest", "for fun", "unwind"].contains(where: { l.contains($0) }) {
            if breakLeft <= 0 {
                return ChatResult(reply: "Today's breaks are used up. They reset tomorrow!", decision: "deny", minutes: 0, goal: "")
            }
            let m = min(15, breakLeft)
            return ChatResult(reply: "Fair, everyone needs one. Enjoy \(m) minutes!", decision: "break", minutes: m, goal: "Break")
        }
        let v = IntentJudge().ruleJudge(intent: last, site: site, recent: [])
        if v.granted {
            return ChatResult(reply: mode == "offtrack" ? "OK, that makes sense. Go ahead." : "Sounds like a real task. You've got \(max(v.minutes, 5)) minutes. Stay on it!",
                              decision: "grant", minutes: max(v.minutes, 5), goal: last)
        }
        return ChatResult(reply: v.reason, decision: "ask", minutes: 0, goal: "")
    }

    #if canImport(FoundationModels)
    @available(macOS 26.0, *)
    @Generable
    struct ChatTurn {
        @Guide(description: "What Hustle says: one or two short, warm sentences")
        var reply: String
        @Guide(description: "ask to keep talking, grant to let them in for a task, break for a break from the allowance, deny to say no", .anyOf(["ask", "grant", "break", "deny"]))
        var decision: String
        @Guide(description: "Minutes of access if granting or giving a break, 1 to 30", .range(1...30))
        var minutes: Int
        @Guide(description: "One-line summary of the task if granting, otherwise empty")
        var goal: String
    }

    @available(macOS 26.0, *)
    @Generable
    struct PageVerdict {
        @Guide(description: "true if this page plausibly moves the user toward their goal")
        var onTrack: Bool
        @Guide(description: "A short reason, one sentence")
        var reason: String
    }

    @available(macOS 26.0, *)
    private func modelChat(sys: String, user: String) async throws -> ChatResult {
        let r = try await LanguageModelSession(instructions: sys).respond(to: user, generating: ChatTurn.self).content
        return ChatResult(reply: r.reply, decision: r.decision, minutes: min(max(r.minutes, 1), 30), goal: r.goal)
    }

    @available(macOS 26.0, *)
    private func modelCheck(sys: String, user: String) async throws -> PageCheck {
        let r = try await LanguageModelSession(instructions: sys).respond(to: user, generating: PageVerdict.self).content
        return PageCheck(allow: r.onTrack, reason: r.onTrack ? "" : "offtrack", why: r.reason)
    }
    #endif
}
