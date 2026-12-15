import Foundation
import WebKit
import Security

/// Seals a secret with drand timelock encryption: nobody, not even us, can open it before the unlock date.
/// The cryptography runs in a hidden WKWebView with the bundled tlock-js (Resources/timelock.js).
@MainActor
final class TimeCapsule: NSObject, WKNavigationDelegate {
    static let shared = TimeCapsule()
    private var web: WKWebView?
    private var ready: CheckedContinuation<Void, Error>?

    private func load() async throws -> WKWebView {
        if let web { return web }
        guard let url = Bundle.main.url(forResource: "timelock", withExtension: "js"),
              let js = try? String(contentsOf: url, encoding: .utf8) else { throw CapsuleError.missingLibrary }
        let config = WKWebViewConfiguration()
        config.userContentController.addUserScript(WKUserScript(source: js, injectionTime: .atDocumentStart, forMainFrameOnly: true))
        let w = WKWebView(frame: .zero, configuration: config)
        w.navigationDelegate = self
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            ready = c
            // A real https origin, so fetch to api.drand.sh works as from any web page.
            w.loadHTMLString("<html></html>", baseURL: URL(string: "https://hustleblocker.local/"))
        }
        web = w
        return w
    }

    nonisolated func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        Task { @MainActor in ready?.resume(); ready = nil }
    }
    nonisolated func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) {
        Task { @MainActor in ready?.resume(throwing: error); ready = nil }
    }

    struct Sealed: Codable { var round: Int; var ciphertext: String; var unlock: Date }

    func seal(_ secret: String, until unlock: Date) async throws -> Sealed {
        let w = try await load()
        let out = try await w.callAsyncJavaScript("return await Timelock.seal(text, ms)",
            arguments: ["text": secret, "ms": unlock.timeIntervalSince1970 * 1000], contentWorld: .page)
        guard let s = out as? String, let d = s.data(using: .utf8),
              let obj = try JSONSerialization.jsonObject(with: d) as? [String: Any],
              let round = obj["round"] as? Int, let ct = obj["ciphertext"] as? String else { throw CapsuleError.sealFailed }
        return Sealed(round: round, ciphertext: ct, unlock: unlock)
    }

    /// Throws "too early" until drand publishes the round.
    func open(_ sealed: Sealed) async throws -> String {
        let w = try await load()
        let out = try await w.callAsyncJavaScript("return await Timelock.open(ct)", arguments: ["ct": sealed.ciphertext], contentWorld: .page)
        guard let s = out as? String else { throw CapsuleError.openFailed }
        return s
    }

    static func randomPassword(length: Int = 64) -> String {
        let alphabet = Array("ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz23456789")
        var bytes = [UInt8](repeating: 0, count: length)
        _ = SecRandomCopyBytes(kSecRandomDefault, length, &bytes)
        return String(bytes.map { alphabet[Int($0) % alphabet.count] })
    }

    // Where the sealed capsule is kept (it's safe to keep: it can't be opened early).
    static var stored: Sealed? {
        get {
            guard let d = SharedConfig.defaults.data(forKey: "timeCapsule") else { return nil }
            return try? JSONDecoder().decode(Sealed.self, from: d)
        }
        set {
            if let v = newValue, let d = try? JSONEncoder().encode(v) { SharedConfig.defaults.set(d, forKey: "timeCapsule") }
            else { SharedConfig.defaults.removeObject(forKey: "timeCapsule") }
        }
    }
}

enum CapsuleError: LocalizedError {
    case missingLibrary, sealFailed, openFailed
    var errorDescription: String? {
        switch self {
        case .missingLibrary: return "The timelock library is missing from the app."
        case .sealFailed: return "Couldn't seal the time capsule. Check your internet and try again."
        case .openFailed: return "Couldn't open the time capsule."
        }
    }
}
