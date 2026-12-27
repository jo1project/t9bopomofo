import Foundation

/// OpenAI-compatible chat completions → next-phrase suggestions (繁中).
actor LLMPredictor {
    static let shared = LLMPredictor()

    struct SuggestResult: Sendable {
        var words: [String]
        var errorMessage: String?
    }

    // ponytail: simple cache - 5 recent successful contexts keyed by base URL + model + context
    private var cache: [(key: String, result: SuggestResult)] = []
    private let cacheSize = 5

    func suggest(after context: String, limit: Int = 5) async -> [String] {
        await suggestDetailed(after: context, limit: limit).words
    }

    func suggestDetailed(after context: String, limit: Int = 5, bypassCache: Bool = false) async -> SuggestResult {
        let trimmed = context.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return SuggestResult(words: [], errorMessage: "上文為空")
        }

        let settings = AppSettings.shared
        guard settings.canUseLLM else {
            let reason = settings.llmBlockedReason
            return SuggestResult(words: [], errorMessage: reason.isEmpty ? "未啟用或未填 API Key" : reason)
        }

        let cacheKey = "\(settings.llmBaseURL.trimmingCharacters(in: .whitespacesAndNewlines))|\(settings.llmModel.trimmingCharacters(in: .whitespacesAndNewlines))|\(trimmed)"
        if !bypassCache, let cached = cache.first(where: { $0.key == cacheKey }) {
            return cached.result
        }

        // ponytail: retry up to 2 times on 429
        var result = await callAPI(context: trimmed, limit: limit)
        if result.errorMessage?.contains("HTTP 429") == true {
            try? await Task.sleep(nanoseconds: 1_000_000_000) // 1s
            result = await callAPI(context: trimmed, limit: limit)
            if result.errorMessage?.contains("HTTP 429") == true {
                try? await Task.sleep(nanoseconds: 2_000_000_000) // 2s
                result = await callAPI(context: trimmed, limit: limit)
            }
        }

        // Cache only successful results so errors never stick across setting changes.
        if !result.words.isEmpty {
            cache.removeAll { $0.key == cacheKey }
            cache.append((key: cacheKey, result: result))
            if cache.count > cacheSize {
                cache.removeFirst()
            }
        }

        return result
    }

    private func callAPI(context: String, limit: Int) async -> SuggestResult {
        let settings = AppSettings.shared
        let base = settings.llmBaseURL
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let model = settings.llmModel.trimmingCharacters(in: .whitespacesAndNewlines)
        let apiKey = settings.llmAPIKey.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: base + "/chat/completions") else {
            return SuggestResult(words: [], errorMessage: "Base URL 無效")
        }

        let prompt = """
        你是繁體中文輸入法聯想引擎。根據使用者刚輸入的文字，預測接下來最可能的接續詞或短語。
        只回傳 JSON 字串陣列，例如 ["好的","可以","謝謝"]，不要其他說明。
        最多 \(limit) 個，每個不超過 8 字。上文：\(context)
        """

        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 12
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue("Bearer \(apiKey)", forHTTPHeaderField: "Authorization")

        let baseLower = base.lowercased()
        let modelLower = model.lowercased()
        let isGroq = baseLower.contains("api.groq.com")
        let isGptOss = modelLower.contains("gpt-oss")
        let isGroqQwen = isGroq && modelLower.contains("qwen")
        let isOpenAIReasoning = modelLower.hasPrefix("o1")
            || modelLower.hasPrefix("o3")
            || modelLower.hasPrefix("o4")
            || modelLower.hasPrefix("gpt-5")

        var body: [String: Any] = [
            "model": model,
            "messages": [
                ["role": "system", "content": "只輸出 JSON 陣列。"],
                ["role": "user", "content": prompt],
            ],
        ]
        if !isOpenAIReasoning {
            body["temperature"] = 0.4
        }
        if isGroq || isGptOss || isOpenAIReasoning {
            body["max_completion_tokens"] = 1024
        } else {
            body["max_tokens"] = 512
        }
        if isGptOss {
            body["reasoning_effort"] = "low"
        } else if isGroqQwen {
            body["reasoning_effort"] = "none"
        }
        req.httpBody = try? JSONSerialization.data(withJSONObject: body)

        do {
            let (data, response) = try await URLSession.shared.data(for: req)
            guard let http = response as? HTTPURLResponse else {
                return SuggestResult(words: [], errorMessage: "無 HTTP 回應")
            }
            guard (200..<300).contains(http.statusCode) else {
                let apiMsg = Self.parseAPIError(from: data) ?? String(data: data, encoding: .utf8) ?? ""
                let clipped = apiMsg.trimmingCharacters(in: .whitespacesAndNewlines)
                let detail = clipped.isEmpty ? "HTTP \(http.statusCode)" : "HTTP \(http.statusCode)：\(clipped.prefix(160))"
                return SuggestResult(words: [], errorMessage: detail)
            }
            return Self.parseResponse(from: data, limit: limit)
        } catch {
            return SuggestResult(words: [], errorMessage: error.localizedDescription)
        }
    }

    private static func parseAPIError(from data: Data) -> String? {
        guard
            let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let err = root["error"] as? [String: Any]
        else { return nil }
        if let message = err["message"] as? String { return message }
        if let code = err["code"] as? String { return code }
        return nil
    }

    private static func parseResponse(from data: Data, limit: Int) -> SuggestResult {
        // OpenAI-style: choices[0].message.content
        guard
            let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
            let choices = root["choices"] as? [[String: Any]],
            let first = choices.first,
            let message = first["message"] as? [String: Any]
        else {
            return SuggestResult(words: [], errorMessage: "回應格式異常（缺少 choices/message）")
        }

        let finishReason = first["finish_reason"] as? String
        let rawContent = (message["content"] as? String) ?? ""
        let text = Self.stripThinkTags(rawContent).trimmingCharacters(in: .whitespacesAndNewlines)
        if text.isEmpty {
            if finishReason == "length" {
                return SuggestResult(words: [], errorMessage: "回應被截斷（推理耗盡 token 上限）")
            }
            return SuggestResult(words: [], errorMessage: "模型回傳空白內容")
        }

        // Prefer JSON array; retry from the last "[" in case prose contained "[".
        if let end = text.lastIndex(of: "]") {
            if let start = text.firstIndex(of: "["), start <= end {
                let jsonText = String(text[start...end])
                if let arr = try? JSONSerialization.jsonObject(with: Data(jsonText.utf8)) as? [Any] {
                    let words = Self.dedupe(arr, limit: limit)
                    if !words.isEmpty {
                        return SuggestResult(words: words, errorMessage: nil)
                    }
                }
            }
            if let start = text.lastIndex(of: "["), start <= end {
                let jsonText = String(text[start...end])
                if let arr = try? JSONSerialization.jsonObject(with: Data(jsonText.utf8)) as? [Any] {
                    let words = Self.dedupe(arr, limit: limit)
                    if !words.isEmpty {
                        return SuggestResult(words: words, errorMessage: nil)
                    }
                }
            }
        }
        // Also accept {"words":[...]} / {"suggestions":[...]}
        if let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start <= end {
            let jsonText = String(text[start...end])
            if let obj = try? JSONSerialization.jsonObject(with: Data(jsonText.utf8)) as? [String: Any] {
                for key in ["words", "suggestions", "candidates", "data"] {
                    if let arr = obj[key] as? [Any] {
                        let words = Self.dedupe(arr, limit: limit)
                        if !words.isEmpty {
                            return SuggestResult(words: words, errorMessage: nil)
                        }
                    }
                }
            }
        }
        return SuggestResult(words: [], errorMessage: "回應無法解析為詞陣列（\(text.prefix(80))）")
    }

    private static func stripThinkTags(_ input: String) -> String {
        var text = input
        while let start = text.range(of: "<think>", options: .caseInsensitive),
              let end = text.range(of: "</think>", options: .caseInsensitive, range: start.upperBound..<text.endIndex) {
            text.removeSubrange(start.lowerBound..<end.upperBound)
        }
        return text
    }

    private static func dedupe(_ arr: [Any], limit: Int) -> [String] {
        var out: [String] = []
        var seen = Set<String>()
        for item in arr {
            let s = "\(item)".trimmingCharacters(in: .whitespacesAndNewlines)
            guard !s.isEmpty, s.count <= 12, !seen.contains(s) else { continue }
            seen.insert(s)
            out.append(s)
            if out.count >= limit { break }
        }
        return out
    }
}
