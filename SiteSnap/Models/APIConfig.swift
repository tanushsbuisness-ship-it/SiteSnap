import Foundation

/// API keys and external service configuration.
/// Get your Anthropic key at: https://console.anthropic.com
enum APIConfig {
    /// Anthropic API key used for AI-assisted photo categorisation.
    /// Replace this value with your key — keep it out of source control.
    static let claudeAPIKey: String = {
        // 1. Check Info.plist first (preferred for production)
        if let key = Bundle.main.object(forInfoDictionaryKey: "ANTHROPIC_API_KEY") as? String,
           !key.isEmpty, key != "$(ANTHROPIC_API_KEY)" {
            return key
        }
        // 2. Fallback: paste your key directly here for development
        return "YOUR_ANTHROPIC_API_KEY"
    }()

    static var hasClaudeKey: Bool {
        !claudeAPIKey.isEmpty && claudeAPIKey != "YOUR_ANTHROPIC_API_KEY"
    }

    /// Sends a minimal text-only ping to the Claude API.
    /// Returns a success message or a descriptive error string.
    static func testClaudeKey() async -> String {
        guard hasClaudeKey else {
            return "❌ No API key — replace YOUR_ANTHROPIC_API_KEY in Secrets.xcconfig"
        }

        let body: [String: Any] = [
            "model": "claude-haiku-4-5-20251001",
            "max_tokens": 10,
            "messages": [["role": "user", "content": "Reply with the word OK"]]
        ]

        guard let url = URL(string: "https://api.anthropic.com/v1/messages"),
              let bodyData = try? JSONSerialization.data(withJSONObject: body)
        else { return "❌ Could not build request" }

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(claudeAPIKey, forHTTPHeaderField: "x-api-key")
        req.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        req.httpBody = bodyData
        req.timeoutInterval = 10

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0

            if status == 200,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let content = (json["content"] as? [[String: Any]])?.first,
               let text = content["text"] as? String {
                return "✅ API key works — Claude replied: \"\(text.trimmingCharacters(in: .whitespacesAndNewlines))\""
            }

            // Surface the API error message if present
            if let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let error = json["error"] as? [String: Any],
               let message = error["message"] as? String {
                return "❌ API error (\(status)): \(message)"
            }

            return "❌ Unexpected response — HTTP \(status)"
        } catch {
            return "❌ Network error: \(error.localizedDescription)"
        }
    }
}
