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

    static func buildChatRequest(
        endpoint: String,
        model: String,
        apiKey: String,
        prompt: String,
        systemPrompt: String = "You are a senior Android & macOS emulator debugging expert. Analyze the crash/error logs concisely: 1) Root Cause, 2) Key Evidence, 3) Actionable Fix Steps."
    ) -> URLRequest? {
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
                    "content": systemPrompt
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

    private struct GeneratedWorkflowPayload: Decodable {
        struct RawStep: Decodable {
            var kind: String
            var value: String?
        }
        var name: String?
        var steps: [RawStep]
    }

    static func parseWorkflowResponse(content: String) -> (name: String?, steps: [AutomationWorkflowStep])? {
        var cleaned = content.trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.hasPrefix("```") {
            let lines = cleaned.components(separatedBy: .newlines)
            let stripped = lines.dropFirst().reversed().drop(while: { $0.trimmingCharacters(in: .whitespaces).hasPrefix("```") }).reversed()
            cleaned = stripped.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        }

        if let data = cleaned.data(using: .utf8),
           let payload = try? JSONDecoder().decode(GeneratedWorkflowPayload.self, from: data) {
            let steps = payload.steps.compactMap { raw -> AutomationWorkflowStep? in
                guard let kind = AutomationStepKind(rawValue: raw.kind) else { return nil }
                return AutomationWorkflowStep(kind: kind, value: kind.requiresValue ? (raw.value ?? "") : "")
            }
            if !steps.isEmpty {
                return (payload.name?.trimmingCharacters(in: .whitespacesAndNewlines), steps)
            }
        }

        if let start = cleaned.firstIndex(of: "{"),
           let end = cleaned.lastIndex(of: "}"),
           start <= end,
           let data = String(cleaned[start...end]).data(using: .utf8),
           let payload = try? JSONDecoder().decode(GeneratedWorkflowPayload.self, from: data) {
            let steps = payload.steps.compactMap { raw -> AutomationWorkflowStep? in
                guard let kind = AutomationStepKind(rawValue: raw.kind) else { return nil }
                return AutomationWorkflowStep(kind: kind, value: kind.requiresValue ? (raw.value ?? "") : "")
            }
            if !steps.isEmpty {
                return (payload.name?.trimmingCharacters(in: .whitespacesAndNewlines), steps)
            }
        }

        if let start = cleaned.firstIndex(of: "["),
           let end = cleaned.lastIndex(of: "]"),
           start <= end,
           let data = String(cleaned[start...end]).data(using: .utf8),
           let rawSteps = try? JSONDecoder().decode([GeneratedWorkflowPayload.RawStep].self, from: data) {
            let steps = rawSteps.compactMap { raw -> AutomationWorkflowStep? in
                guard let kind = AutomationStepKind(rawValue: raw.kind) else { return nil }
                return AutomationWorkflowStep(kind: kind, value: kind.requiresValue ? (raw.value ?? "") : "")
            }
            if !steps.isEmpty {
                return (nil, steps)
            }
        }

        return nil
    }

    static func generateWorkflow(
        config: AIConfig,
        instruction: String,
        session: URLSession
    ) async throws -> (name: String?, steps: [AutomationWorkflowStep]) {
        let systemPrompt = """
        Convert the user's Android automation instruction into JSON ONLY (no prose, no markdown).
        Output format: {"name":"Short Name","steps":[{"kind":"<kind>","value":"<value>"}]}.
        Allowed kinds and value formats:
        - clearData: package name (e.g. "com.example.app")
        - installAPK: local apk path
        - setDarkMode: "true" or "false"
        - setProxy: "host:port" or "" to clear
        - openDeepLink: URI (e.g. "myapp://home")
        - takeScreenshot: ""
        - waitSeconds: seconds string (e.g. "2")
        - shellCommand: adb shell command (e.g. "am start -a android.settings.SETTINGS")
        - grantPermission: "<package> <permission>"
        - tapCoordinates: "x,y"
        - inputText: text string
        """
        guard let request = buildChatRequest(
            endpoint: config.endpoint,
            model: config.model,
            apiKey: config.apiKey,
            prompt: instruction,
            systemPrompt: systemPrompt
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
        guard let content = parseChatResponse(data: data),
              let parsed = parseWorkflowResponse(content: content) else {
            throw NSError(domain: "DroidBoxAI", code: -2, userInfo: [
                NSLocalizedDescriptionKey: "未能从模型响应中解析出有效的流水线步骤"
            ])
        }
        return parsed
    }
}
