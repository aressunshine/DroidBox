import Foundation
import Security

enum AIDiagnosticsService {
    private static let endpointKey = "droidbox.ai.endpoint"
    private static let modelKey = "droidbox.ai.model"
    private static let keychainService = "com.droidbox.emulator.ai"
    private static let keychainAccount = "apiKey"

    static func loadAIConfig() -> AIConfig {
        let defaults = UserDefaults.standard
        let endpoint = defaults.string(forKey: endpointKey) ?? "https://api.openai.com/v1/chat/completions"
        let model = defaults.string(forKey: modelKey) ?? "gpt-4o-mini"
        let apiKey = loadAPIKeyFromKeychain() ?? ""
        return AIConfig(endpoint: endpoint, model: model, apiKey: apiKey)
    }

    static func saveAIConfig(_ config: AIConfig) {
        let defaults = UserDefaults.standard
        defaults.set(config.endpoint.trimmingCharacters(in: .whitespacesAndNewlines), forKey: endpointKey)
        defaults.set(config.model.trimmingCharacters(in: .whitespacesAndNewlines), forKey: modelKey)
        saveAPIKeyToKeychain(config.apiKey.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private static func loadAPIKeyFromKeychain() -> String? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne
        ]
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status == errSecSuccess, let data = item as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    private static func saveAPIKeyToKeychain(_ apiKey: String) {
        let baseQuery: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: keychainService,
            kSecAttrAccount as String: keychainAccount
        ]
        SecItemDelete(baseQuery as CFDictionary)
        guard !apiKey.isEmpty, let data = apiKey.data(using: .utf8) else { return }
        var addQuery = baseQuery
        addQuery[kSecValueData as String] = data
        SecItemAdd(addQuery as CFDictionary, nil)
    }

    static func buildChatRequest(endpoint: String, model: String, apiKey: String, prompt: String) -> URLRequest? {
        guard let url = URL(string: endpoint.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            return nil
        }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.timeoutInterval = 45
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let cleanKey = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        if !cleanKey.isEmpty {
            request.setValue("Bearer \(cleanKey)", forHTTPHeaderField: "Authorization")
        }

        let body: [String: Any] = [
            "model": model.trimmingCharacters(in: .whitespacesAndNewlines),
            "temperature": 0.2,
            "messages": [
                [
                    "role": "system",
                    "content": "You are a senior Android & macOS emulator debugging expert. Analyze the crash/error logs concisely: 1) Root Cause, 2) Key Evidence, 3) Actionable Fix Steps."
                ],
                [
                    "role": "user",
                    "content": prompt
                ]
            ]
        ]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return request
    }

    static func parseChatResponse(data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let choices = json["choices"] as? [[String: Any]],
              let first = choices.first,
              let message = first["message"] as? [String: Any],
              let content = message["content"] as? String else {
            return nil
        }
        return content.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func analyzeCrash(
        config: AIConfig,
        title: String,
        logs: String,
        context: String,
        session: URLSession
    ) async throws -> String {
        let trimmedLogs = String(logs.suffix(6000))
        let prompt = """
        Issue: \(title)
        Context: \(context.isEmpty ? "macOS DroidBox" : context)

        Logs:
        ```
        \(trimmedLogs)
        ```
        """
        guard let request = buildChatRequest(
            endpoint: config.endpoint,
            model: config.model,
            apiKey: config.apiKey,
            prompt: prompt
        ) else {
            throw NSError(domain: "DroidBoxAI", code: -1, userInfo: [
                NSLocalizedDescriptionKey: "无效的 AI Endpoint URL"
            ])
        }

        let (data, response) = try await session.data(for: request)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            let errText = String(data: data, encoding: .utf8) ?? "HTTP \(http.statusCode)"
            throw NSError(domain: "DroidBoxAI", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: "AI 请求失败 (HTTP \(http.statusCode)): \(errText.prefix(240))"
            ])
        }
        guard let content = parseChatResponse(data: data), !content.isEmpty else {
            throw NSError(domain: "DroidBoxAI", code: -2, userInfo: [
                NSLocalizedDescriptionKey: "未能从模型响应中解析分析内容"
            ])
        }
        return content
    }
}
