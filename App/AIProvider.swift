import Foundation
import Security

/// Which AI judges intents. On-device is the default; a cloud model can be used with the user's own key.
enum AIProvider: String, CaseIterable, Identifiable {
    case onDevice = "On-device (Apple)"
    case openAI = "OpenAI"
    case anthropic = "Anthropic"
    var id: String { rawValue }

    static var current: AIProvider {
        get { AIProvider(rawValue: UserDefaults.standard.string(forKey: "aiProvider") ?? "") ?? .onDevice }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: "aiProvider") }
    }
}

/// The user's API key, kept in the Keychain, never in a file.
enum KeyStore {
    private static let service = "com.wiztek.hustleblocker.apikey"

    static func get(_ p: AIProvider) -> String? {
        var q = base(p); q[kSecReturnData as String] = true; q[kSecMatchLimit as String] = kSecMatchLimitOne
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func set(_ key: String, for p: AIProvider) {
        SecItemDelete(base(p) as CFDictionary)
        guard !key.isEmpty else { return }
        var q = base(p); q[kSecValueData as String] = Data(key.utf8)
        SecItemAdd(q as CFDictionary, nil)
    }

    private static func base(_ p: AIProvider) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service, kSecAttrAccount as String: p.rawValue]
    }
}

/// Asks a cloud model for a verdict as JSON.
struct CloudJudge {
    let provider: AIProvider
    let key: String

    /// Sends one system + user prompt and returns the JSON object the model answered with.
    func ask(system: String, user: String, maxTokens: Int = 300) async throws -> [String: Any] {
        var req: URLRequest
        let body: [String: Any]
        switch provider {
        case .openAI:
            req = URLRequest(url: URL(string: "https://api.openai.com/v1/chat/completions")!)
            req.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            body = ["model": "gpt-4o-mini", "response_format": ["type": "json_object"],
                    "messages": [["role": "system", "content": system], ["role": "user", "content": user]]]
        case .anthropic:
            req = URLRequest(url: URL(string: "https://api.anthropic.com/v1/messages")!)
            req.setValue(key, forHTTPHeaderField: "x-api-key")
            req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
            body = ["model": "claude-3-5-haiku-latest", "max_tokens": maxTokens, "system": system,
                    "messages": [["role": "user", "content": user]]]
        case .onDevice:
            throw URLError(.unsupportedURL)
        }
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.timeoutInterval = 20
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, _) = try await URLSession.shared.data(for: req)
        let root = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        var text = ""
        if provider == .openAI {
            text = (((root?["choices"] as? [[String: Any]])?.first?["message"] as? [String: Any])?["content"] as? String) ?? ""
        } else {
            text = ((root?["content"] as? [[String: Any]])?.first?["text"] as? String) ?? ""
        }
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"),
              let obj = try JSONSerialization.jsonObject(with: Data(text[start...end].utf8)) as? [String: Any]
        else { throw URLError(.cannotParseResponse) }
        return obj
    }

    func judge(prompt: String, instructions: String) async throws -> Verdict {
        let obj = try await ask(system: instructions + "\nAnswer with only JSON: {\"grant\": bool, \"minutes\": int, \"reason\": string}.",
                                user: prompt, maxTokens: 200)
        guard let grant = obj["grant"] as? Bool else { throw URLError(.cannotParseResponse) }
        let minutes = (obj["minutes"] as? Int) ?? 5
        return Verdict(granted: grant, minutes: min(max(minutes, 2), 15), reason: (obj["reason"] as? String) ?? "")
    }
}
