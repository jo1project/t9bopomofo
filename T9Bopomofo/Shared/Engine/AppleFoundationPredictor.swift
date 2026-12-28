import Foundation
#if canImport(FoundationModels)
import FoundationModels

@available(iOS 26.0, *)
@Generable
fileprivate struct NextWordSuggestions {
    @Guide(description: "最多5個台灣繁體中文口語接下來最可能接續的詞或短語，每個1到6字，不可含標點符號，不可重複上文。")
    var suggestions: [String]
}
#endif

/// On-device next-word prediction powered by Apple's `FoundationModels` (`SystemLanguageModel`).
///
/// Safe to compile and run on older SDKs / iOS 17–25: checks `#if canImport(FoundationModels)`
/// and `@available(iOS 26.0, *)` at runtime, degrading gracefully without surfacing errors to
/// the typing bar.
actor AppleFoundationPredictor {
    static let shared = AppleFoundationPredictor()

    struct SuggestResult: Sendable {
        var words: [String]
        var errorMessage: String?
    }

    enum AvailabilityStatus: Sendable, Equatable {
        case available
        case sdkUnavailable
        case osTooOld
        case deviceNotEligible
        case appleIntelligenceNotEnabled
        case modelNotReady
        case other(String)
    }

    private static let instructions = """
    你是台灣繁體中文手機鍵盤的下一詞預測引擎。
    根據使用者剛輸入的上文，預測接下來最自然、最可能輸入的台灣繁體中文接續詞或短語（每個 1 到 6 字）。
    只使用繁體中文，不要簡體字，不要加標點符號，不要重複上文結尾，不要任何解釋。
    """

    private static let trimChars = CharacterSet.whitespacesAndNewlines
        .union(CharacterSet(charactersIn: "，。！？、；：「」『』（）()[]【】….,!?;:\"'"))

    // Stored as AnyObject? so the actor stays compatible with iOS 17 deployment target.
    private var cachedSession: AnyObject?
    private var sessionUses = 0
    private var cache: [(key: String, result: SuggestResult)] = []
    private let cacheSize = 12

    nonisolated static var availability: AvailabilityStatus {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available:
                return .available
            case .unavailable(let reason):
                switch reason {
                case .deviceNotEligible:
                    return .deviceNotEligible
                case .appleIntelligenceNotEnabled:
                    return .appleIntelligenceNotEnabled
                case .modelNotReady:
                    return .modelNotReady
                @unknown default:
                    return .other("無法使用（\(String(describing: reason))）")
                }
            }
        } else {
            return .osTooOld
        }
        #else
        return .sdkUnavailable
        #endif
    }

    nonisolated static var isAvailable: Bool {
        availability == .available
    }

    nonisolated static var statusDescription: String {
        switch availability {
        case .available:
            return "可用（裝置端離線推論）"
        case .sdkUnavailable:
            return "此版本未包含 iOS 26 SDK（需 Xcode 26 編譯）"
        case .osTooOld:
            return "需要 iOS 26 或更新版本"
        case .deviceNotEligible:
            return "此裝置硬體不支援 Apple Intelligence"
        case .appleIntelligenceNotEnabled:
            return "請在系統「設定」開啟 Apple Intelligence"
        case .modelNotReady:
            return "系統模型下載或準備中，稍後自動啟用"
        case .other(let msg):
            return msg
        }
    }

    /// Pre-warms the on-device language model session so the first prediction responds faster.
    func prewarmIfAvailable() {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *), Self.isAvailable {
            let session = currentOrNewSession()
            if !session.isResponding {
                session.prewarm()
            }
        }
        #endif
    }

    func suggest(after context: String, limit: Int = 5) async -> [String] {
        await suggestDetailed(after: context, limit: limit).words
    }

    func suggestDetailed(after context: String, limit: Int = 5, bypassCache: Bool = false) async -> SuggestResult {
        let trimmed = context.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return SuggestResult(words: [], errorMessage: "上文為空")
        }

        guard Self.isAvailable else {
            return SuggestResult(words: [], errorMessage: Self.statusDescription)
        }

        if !bypassCache, let cached = cache.first(where: { $0.key == trimmed }) {
            return cached.result
        }

        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            let session = currentOrNewSession()
            sessionUses += 1
            do {
                let options = GenerationOptions(temperature: 0.3, maximumResponseTokens: 80)
                let response = try await session.respond(
                    generating: NextWordSuggestions.self,
                    options: options
                ) {
                    "上文：\(trimmed)\n請預測接下來最可能的 \(limit) 個台灣繁體中文接續詞或短語。"
                }
                let words = Self.sanitize(response.content.suggestions, context: trimmed, limit: limit)
                let result = SuggestResult(words: words, errorMessage: words.isEmpty ? "無可用建議" : nil)
                if !words.isEmpty {
                    cache.removeAll { $0.key == trimmed }
                    cache.append((key: trimmed, result: result))
                    if cache.count > cacheSize {
                        cache.removeFirst()
                    }
                }
                return result
            } catch let error as LanguageModelSession.GenerationError {
                switch error {
                case .exceededContextWindowSize, .concurrentRequests:
                    cachedSession = nil
                    sessionUses = 0
                    return SuggestResult(words: [], errorMessage: error.localizedDescription)
                case .guardrailViolation, .refusal:
                    return SuggestResult(words: [], errorMessage: "安全審查略過此上文")
                case .assetsUnavailable, .decodingFailure:
                    return SuggestResult(words: [], errorMessage: error.localizedDescription)
                default:
                    return SuggestResult(words: [], errorMessage: error.localizedDescription)
                }
            } catch {
                // Reset session on unexpected XPC / sandbox errors so the next attempt starts clean.
                cachedSession = nil
                sessionUses = 0
                return SuggestResult(words: [], errorMessage: error.localizedDescription)
            }
        }
        #endif
        return SuggestResult(words: [], errorMessage: Self.statusDescription)
    }

    #if canImport(FoundationModels)
    @available(iOS 26.0, *)
    private func currentOrNewSession() -> LanguageModelSession {
        if let existing = cachedSession as? LanguageModelSession,
           !existing.isResponding,
           sessionUses < 6 {
            return existing
        }
        let fresh = LanguageModelSession(instructions: Self.instructions)
        cachedSession = fresh
        sessionUses = 0
        return fresh
    }
    #endif

    private static func sanitize(_ raw: [String], context: String, limit: Int) -> [String] {
        var out: [String] = []
        var seen = Set<String>()
        for item in raw {
            let cleaned = item.trimmingCharacters(in: trimChars)
            guard !cleaned.isEmpty, cleaned.count <= 8 else { continue }
            guard !context.hasSuffix(cleaned) else { continue }
            if seen.insert(cleaned).inserted {
                out.append(cleaned)
                if out.count >= limit { break }
            }
        }
        return out
    }
}
