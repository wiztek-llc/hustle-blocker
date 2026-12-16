import Foundation
import Network

struct HTTPRequest {
    var method: String
    var path: String
    var query: [String: String]
    var body: Data

    static func parse(_ d: Data) -> HTTPRequest? {
        guard let r = d.range(of: Data("\r\n\r\n".utf8)),
              let head = String(data: d[d.startIndex..<r.lowerBound], encoding: .utf8) else { return nil }
        let lines = head.components(separatedBy: "\r\n")
        let parts = lines.first?.split(separator: " ") ?? []
        guard parts.count >= 2 else { return nil }
        var length = 0
        for l in lines.dropFirst() {
            let kv = l.split(separator: ":", maxSplits: 1)
            if kv.count == 2, kv[0].lowercased() == "content-length" {
                length = Int(kv[1].trimmingCharacters(in: .whitespaces)) ?? 0
            }
        }
        let body = d[r.upperBound...]
        guard body.count >= length else { return nil }
        let target = String(parts[1])
        let comps = URLComponents(string: "http://localhost" + target)
        var q: [String: String] = [:]
        for i in comps?.queryItems ?? [] { q[i.name] = i.value ?? "" }
        return HTTPRequest(method: String(parts[0]), path: comps?.path ?? target, query: q, body: Data(body.prefix(length)))
    }
}

struct HTTPResponse {
    var status: Int = 200
    var type: String = "application/json"
    var body: Data

    static func json<T: Encodable>(_ v: T) -> HTTPResponse {
        HTTPResponse(body: (try? JSONEncoder().encode(v)) ?? Data("{}".utf8))
    }
    static func text(_ s: String, status: Int = 200) -> HTTPResponse {
        HTTPResponse(status: status, type: "text/plain; charset=utf-8", body: Data(s.utf8))
    }
    var data: Data {
        let head = "HTTP/1.1 \(status) \(status == 200 ? "OK" : "Error")\r\nContent-Type: \(type)\r\nContent-Length: \(body.count)\r\n"
            + "Cache-Control: no-store\r\nAccess-Control-Allow-Origin: *\r\nAccess-Control-Allow-Headers: content-type\r\nConnection: close\r\n\r\n"
        var d = Data(head.utf8)
        d.append(body)
        return d
    }
}

/// A tiny HTTP server on 127.0.0.1 that serves the robot page and the API the Chrome extension calls.
final class GateServer: @unchecked Sendable {
    static let port: UInt16 = 47321
    private var listener: NWListener?
    private let handler: @Sendable (HTTPRequest) async -> HTTPResponse

    init(handler: @escaping @Sendable (HTTPRequest) async -> HTTPResponse) { self.handler = handler }

    func start() {
        let p = NWParameters.tcp
        p.requiredInterfaceType = .loopback
        p.allowLocalEndpointReuse = true
        guard let port = NWEndpoint.Port(rawValue: Self.port), let l = try? NWListener(using: p, on: port) else { return }
        l.newConnectionHandler = { [weak self] c in self?.serve(c) }
        l.stateUpdateHandler = { [weak self] state in
            if case .failed = state {
                self?.listener?.cancel()
                DispatchQueue.global().asyncAfter(deadline: .now() + 3) { self?.start() }
            }
        }
        l.start(queue: .global(qos: .userInitiated))
        listener = l
    }

    private func serve(_ c: NWConnection) {
        c.start(queue: .global(qos: .userInitiated))
        read(c, Data())
    }

    private func read(_ c: NWConnection, _ buf: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 16) { [weak self] data, _, done, err in
            guard let self else { c.cancel(); return }
            var b = buf
            if let data { b.append(data) }
            if let req = HTTPRequest.parse(b) {
                let h = self.handler
                Task {
                    let resp = await h(req)
                    c.send(content: resp.data, completion: .contentProcessed { _ in c.cancel() })
                }
            } else if done || err != nil || b.count > (1 << 20) {
                c.cancel()
            } else {
                self.read(c, b)
            }
        }
    }
}

/// When the Chrome extension last checked in. Once it has ever connected, social sites only open in Chrome
/// while it's alive, so switching it off or using another browser doesn't get around the robot.
enum GateStore {
    static func seen() {
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "extensionSeen")
        UserDefaults.standard.set(true, forKey: "extensionEver")
    }
    static var lastSeen: Date? {
        let t = UserDefaults.standard.double(forKey: "extensionSeen")
        return t > 0 ? Date(timeIntervalSince1970: t) : nil
    }
    static var ever: Bool { UserDefaults.standard.bool(forKey: "extensionEver") }
    static var alive: Bool { lastSeen.map { Date().timeIntervalSince($0) < 120 } ?? false }
}

struct GateState: Codable { var site: String; var host: String; var hasPass: Bool; var goal: String; var minutesLeft: Int; var breakLeft: Int; var breakPerDay: Int }
struct CheckRequest: Codable { var url: String; var title: String?; var text: String?; var phase: String? }
struct ChatRequest: Codable { var url: String; var mode: String; var messages: [ChatMessage] }

extension AppModel {
    static func pageKey(_ s: String) -> String {
        guard var c = URLComponents(string: s) else { return s }
        c.fragment = nil
        c.host = c.host?.lowercased()
        return c.string ?? s
    }

    func site(forURL s: String) -> (host: String, site: String?) {
        let host = (URL(string: s)?.host ?? "").lowercased()
        return (host, DomainMatch.socialSite(for: host, enabled: Set(Settings.enabledSites), custom: Set(Settings.customSites)))
    }

    func route(_ r: HTTPRequest) async -> HTTPResponse {
        if r.method == "OPTIONS" { return .text("") }
        switch r.path {
        case "/", "/gate":
            guard let u = Bundle.main.url(forResource: "gate", withExtension: "html"),
                  let d = try? Data(contentsOf: u) else { return .text("gate page missing", status: 500) }
            return HTTPResponse(type: "text/html; charset=utf-8", body: d)
        case "/api/sites":
            return .json(["domains": SharedConfig.domains(enabled: Set(Settings.enabledSites)) + Settings.customSites])
        case "/api/heartbeat":
            GateStore.seen()
            return .json(["ok": true])
        case "/api/state":
            let url = r.query["url"] ?? ""
            let (host, site) = site(forURL: url)
            let p = site.flatMap { PassStore.activePass(for: $0) }
            let left = p.map { max(0, Int($0.expires.timeIntervalSinceNow / 60)) } ?? 0
            return .json(GateState(site: site ?? host, host: host, hasPass: p != nil, goal: p?.intent ?? "", minutesLeft: left,
                                   breakLeft: Settings.breakLeftToday, breakPerDay: Settings.breakMinutesPerDay))
        case "/api/check":
            GateStore.seen()
            guard let c = try? JSONDecoder().decode(CheckRequest.self, from: r.body) else { return .text("bad request", status: 400) }
            return .json(await checkPage(c.url, title: c.title ?? "", text: c.text ?? "", phase: c.phase ?? "content"))
        case "/api/chat":
            guard let c = try? JSONDecoder().decode(ChatRequest.self, from: r.body) else { return .text("bad request", status: 400) }
            return .json(await chatTurn(c))
        default:
            return .text("not found", status: 404)
        }
    }

    /// Home pages pass without a check: you need them to search.
    static func isHome(_ s: String) -> Bool {
        guard let u = URL(string: s) else { return false }
        let p = u.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return p.isEmpty
    }

    /// phase "nav": before the page loads, only the pass is checked. phase "content": the page's readable text is
    /// judged against the goal.
    func checkPage(_ url: String, title: String, text: String, phase: String) async -> PageCheck {
        let (_, siteName) = site(forURL: url)
        guard let site = siteName else { return PageCheck(allow: true, reason: "", why: "") }
        guard let pass = PassStore.activePass(for: site) else { return PageCheck(allow: false, reason: "nopass", why: "") }
        if phase == "nav" || Self.isHome(url) || pass.isBreak == true { return PageCheck(allow: true, reason: "", why: "") }
        let key = Self.pageKey(url)
        if (pass.allowedURLs ?? []).contains(key) { return PageCheck(allow: true, reason: "", why: "") }
        let cacheKey = key + "\u{1}" + title
        if let c = pageCache[cacheKey], c.date > pass.granted { return c.check }
        let v = await bouncer.check(url: url, title: title, text: text, site: site, goal: pass.intent)
        pageCache[cacheKey] = (v, Date())
        if !v.allow {
            PassStore.append(PassRequest(site: site, intent: "Opened \(title.isEmpty ? key : title)", date: Date(), granted: false, minutes: 0, reason: v.why))
        }
        return v
    }

    func chatTurn(_ c: ChatRequest) async -> ChatResult {
        let (host, siteName) = site(forURL: c.url)
        let site = siteName ?? host
        let pass = PassStore.activePass(for: site)
        let mode = (c.mode == "offtrack" && pass != nil) ? "offtrack" : "enter"
        var r = await bouncer.chat(site: site, mode: mode, goal: pass?.intent, url: c.url,
                                   breakLeft: Settings.breakLeftToday, messages: c.messages)
        let lastUser = c.messages.last(where: { $0.role == "user" })?.text ?? ""
        if r.decision == "break" {
            let left = Settings.breakLeftToday
            if left <= 0 {
                r = ChatResult(reply: "Today's breaks are used up. They reset tomorrow!", decision: "deny", minutes: 0, goal: "")
            } else {
                r.minutes = min(max(r.minutes, 1), min(left, 30))
                r.goal = "Break"
                Settings.useBreak(r.minutes)
                PassStore.grant(site: site, intent: "Break", minutes: r.minutes, isBreak: true)
                pageCache.removeAll()
            }
        } else if r.decision == "grant" {
            if mode == "offtrack" { PassStore.allowURL(Self.pageKey(c.url), site: site) }
            else { PassStore.grant(site: site, intent: r.goal.isEmpty ? lastUser : r.goal, minutes: r.minutes) }
            pageCache.removeAll()
        }
        if r.decision != "ask" {
            // (breaks are logged too, so the week view shows them)
            PassStore.append(PassRequest(site: site, intent: lastUser, date: Date(), granted: r.decision == "grant" || r.decision == "break",
                                         minutes: r.minutes, reason: r.reply))
        }
        tick()   // send the new pass to the filter straight away
        return r
    }
}
