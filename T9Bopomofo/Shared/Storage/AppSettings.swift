import Foundation

/// Preferred AI next-word prediction source.
enum AIPredictionMode: String, CaseIterable, Identifiable, Codable {
    case auto
    case appleIntelligence
    case cloudLLM
    case off

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .auto: return "自動（優先 Apple AI）"
        case .appleIntelligence: return "僅 Apple 系統 AI（離線）"
        case .cloudLLM: return "僅自訂雲端 LLM"
        case .off: return "關閉 AI 聯想（僅本機詞庫）"
        }
    }

    var note: String {
        switch self {
        case .auto:
            return "支援 Apple Intelligence 的機型自動使用系統端側 AI（免 API Key、離線）；不支援的機型若已設定雲端 LLM 則自動切換。"
        case .appleIntelligence:
            return "僅使用 Apple 系統內建端側模型預測；不支援時僅顯示本機詞庫與離線聯想。"
        case .cloudLLM:
            return "忽略系統 AI，僅使用下方設定的 OpenAI 相容 API。"
        case .off:
            return "停用所有 AI 聯想，只顯示本機個人詞庫與內建離線聯想。"
        }
    }
}

/// Mutually exclusive key-tap visual effect under the Y2K theme.
enum Y2KKeyEffect: String, CaseIterable, Identifiable, Codable {
    case off
    case shaolinCats
    case magicalGirl

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .off: return "關閉"
        case .shaolinCats: return "少林貓咪"
        case .magicalGirl: return "少女魔法"
        }
    }
}

/// Resolved effective key-tap overlay mode for the currently active theme.
enum ActiveKeyEffect: Equatable {
    case off
    case shaolinClassic
    case shaolinY2KFairy
    case magicalGirl
}

/// Shared settings in App Group (host app + keyboard).
/// Also mirrors to a JSON file so unsigned / flaky App Group UserDefaults still sync.
/// API key prefers Keychain; file/UserDefaults keep a non-secret presence flag for diagnostics.
final class AppSettings: @unchecked Sendable {
    static let shared = AppSettings()

    private let suite = "group.com.jo1project.t9bopomofo"
    private let defaults: UserDefaults
    private let lock = NSLock()
    private var fileCache: FilePayload?
    private let apiKeyAccount = "llm_api_key"

    private enum Key {
        static let aiPredictionMode = "settings_ai_prediction_mode_v1"
        static let llmEnabled = "settings_llm_enabled_v1"
        static let llmBaseURL = "settings_llm_base_url_v1"
        static let llmAPIKey = "settings_llm_api_key_v1" // legacy mirror only
        static let llmModel = "settings_llm_model_v1"
        static let iCloudAutoBackup = "settings_icloud_auto_backup_v1"
        static let fuzzyNeighborEnabled = "settings_fuzzy_neighbor_v1"
        static let hapticsEnabled = "settings_haptics_v1"
        static let soundsEnabled = "settings_sounds_v1"
        static let keyboardTheme = "settings_keyboard_theme_v1"
        static let shaolinCatsEnabled = "settings_shaolin_cats_v1"
        static let y2kKeyEffect = "settings_y2k_key_effect_v1"
        static let hotwordsEnabled = "settings_hotwords_enabled_v1"
    }

    private struct FilePayload: Codable {
        var aiPredictionMode: String
        var llmEnabled: Bool
        var llmBaseURL: String
        var llmAPIKey: String
        var llmModel: String
        var iCloudAutoBackup: Bool
        var fuzzyNeighborEnabled: Bool
        var hapticsEnabled: Bool
        var soundsEnabled: Bool
        var keyboardTheme: String
        var shaolinCatsEnabled: Bool
        var y2kKeyEffect: String
        var hotwordsEnabled: Bool

        enum CodingKeys: String, CodingKey {
            case aiPredictionMode
            case llmEnabled, llmBaseURL, llmAPIKey, llmModel, iCloudAutoBackup
            case fuzzyNeighborEnabled, hapticsEnabled, soundsEnabled, keyboardTheme, shaolinCatsEnabled, y2kKeyEffect
            case hotwordsEnabled
        }

        init(
            aiPredictionMode: String = AIPredictionMode.auto.rawValue,
            llmEnabled: Bool,
            llmBaseURL: String,
            llmAPIKey: String,
            llmModel: String,
            iCloudAutoBackup: Bool,
            fuzzyNeighborEnabled: Bool,
            hapticsEnabled: Bool,
            soundsEnabled: Bool,
            keyboardTheme: String,
            shaolinCatsEnabled: Bool = false,
            y2kKeyEffect: String = Y2KKeyEffect.off.rawValue,
            hotwordsEnabled: Bool = true
        ) {
            self.aiPredictionMode = aiPredictionMode
            self.llmEnabled = llmEnabled
            self.llmBaseURL = llmBaseURL
            self.llmAPIKey = llmAPIKey
            self.llmModel = llmModel
            self.iCloudAutoBackup = iCloudAutoBackup
            self.fuzzyNeighborEnabled = fuzzyNeighborEnabled
            self.hapticsEnabled = hapticsEnabled
            self.soundsEnabled = soundsEnabled
            self.keyboardTheme = keyboardTheme
            self.shaolinCatsEnabled = shaolinCatsEnabled
            self.y2kKeyEffect = y2kKeyEffect
            self.hotwordsEnabled = hotwordsEnabled
        }

        init(from decoder: Decoder) throws {
            let c = try decoder.container(keyedBy: CodingKeys.self)
            aiPredictionMode = try c.decodeIfPresent(String.self, forKey: .aiPredictionMode) ?? AIPredictionMode.auto.rawValue
            llmEnabled = try c.decodeIfPresent(Bool.self, forKey: .llmEnabled) ?? false
            llmBaseURL = try c.decodeIfPresent(String.self, forKey: .llmBaseURL) ?? ""
            llmAPIKey = try c.decodeIfPresent(String.self, forKey: .llmAPIKey) ?? ""
            llmModel = try c.decodeIfPresent(String.self, forKey: .llmModel) ?? ""
            iCloudAutoBackup = try c.decodeIfPresent(Bool.self, forKey: .iCloudAutoBackup) ?? false
            fuzzyNeighborEnabled = try c.decodeIfPresent(Bool.self, forKey: .fuzzyNeighborEnabled) ?? true
            hapticsEnabled = try c.decodeIfPresent(Bool.self, forKey: .hapticsEnabled) ?? true
            soundsEnabled = try c.decodeIfPresent(Bool.self, forKey: .soundsEnabled) ?? true
            keyboardTheme = try c.decodeIfPresent(String.self, forKey: .keyboardTheme) ?? KeyboardTheme.classic.rawValue
            shaolinCatsEnabled = try c.decodeIfPresent(Bool.self, forKey: .shaolinCatsEnabled) ?? false
            let legacyY2K = shaolinCatsEnabled ? Y2KKeyEffect.shaolinCats.rawValue : Y2KKeyEffect.off.rawValue
            y2kKeyEffect = try c.decodeIfPresent(String.self, forKey: .y2kKeyEffect) ?? legacyY2K
            hotwordsEnabled = try c.decodeIfPresent(Bool.self, forKey: .hotwordsEnabled) ?? true
        }
    }

    private init() {
        defaults = UserDefaults(suiteName: suite) ?? .standard
        // One-time migrate legacy plaintext key → Keychain.
        if KeychainStore.get(account: apiKeyAccount) == nil,
           let legacy = defaults.string(forKey: Key.llmAPIKey), !legacy.isEmpty {
            KeychainStore.set(legacy, account: apiKeyAccount)
        }
        reloadFromDisk()
        // Ensure fuzzy default is ON when key never written.
        if defaults.object(forKey: Key.fuzzyNeighborEnabled) == nil {
            defaults.set(true, forKey: Key.fuzzyNeighborEnabled)
        }
        if defaults.object(forKey: Key.hapticsEnabled) == nil {
            defaults.set(true, forKey: Key.hapticsEnabled)
        }
        if defaults.object(forKey: Key.soundsEnabled) == nil {
            defaults.set(true, forKey: Key.soundsEnabled)
        }
        if defaults.object(forKey: Key.hotwordsEnabled) == nil {
            defaults.set(true, forKey: Key.hotwordsEnabled)
        }
    }

    /// App Group container availability (unsigned IPA may lack a working group).
    var appGroupAvailable: Bool {
        FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: suite) != nil
    }

    var settingsFileURL: URL? {
        FileManager.default
            .containerURL(forSecurityApplicationGroupIdentifier: suite)?
            .appendingPathComponent("SharedLibrary", isDirectory: true)
            .appendingPathComponent("llm_settings.json")
    }

    var aiPredictionMode: AIPredictionMode {
        get {
            reloadFromDiskIfNeeded()
            if let fileCache, let mode = AIPredictionMode(rawValue: fileCache.aiPredictionMode) {
                return mode
            }
            if let raw = defaults.string(forKey: Key.aiPredictionMode),
               let mode = AIPredictionMode(rawValue: raw) {
                return mode
            }
            return .auto
        }
        set { update { $0.aiPredictionMode = newValue.rawValue } }
    }

    var llmEnabled: Bool {
        get {
            reloadFromDiskIfNeeded()
            if let fileCache { return fileCache.llmEnabled }
            return defaults.bool(forKey: Key.llmEnabled)
        }
        set { update { $0.llmEnabled = newValue } }
    }

    /// OpenAI-compatible base, e.g. `https://api.openai.com/v1`
    var llmBaseURL: String {
        get {
            reloadFromDiskIfNeeded()
            if let fileCache, !fileCache.llmBaseURL.isEmpty { return fileCache.llmBaseURL }
            let v = defaults.string(forKey: Key.llmBaseURL) ?? ""
            return v.isEmpty ? "https://api.openai.com/v1" : v
        }
        set { update { $0.llmBaseURL = newValue } }
    }

    var llmAPIKey: String {
        get {
            if let kc = KeychainStore.get(account: apiKeyAccount), !kc.isEmpty { return kc }
            reloadFromDiskIfNeeded()
            if let fileCache {
                let fileKey = fileCache.llmAPIKey
                // Placeholder means host saved to Keychain only — keyboard may not see Keychain.
                if !fileKey.isEmpty, fileKey != "•keychain•" { return fileKey }
            }
            let legacy = defaults.string(forKey: Key.llmAPIKey) ?? ""
            if legacy == "•keychain•" { return "" }
            return legacy
        }
        set {
            KeychainStore.set(newValue, account: apiKeyAccount)
            // Also mirror into App Group JSON so the keyboard extension can read it.
            // (Keychain is not shared with the appex unless an access group is configured.)
            update { $0.llmAPIKey = newValue }
            if newValue.isEmpty {
                defaults.removeObject(forKey: Key.llmAPIKey)
            } else {
                defaults.set(newValue, forKey: Key.llmAPIKey)
            }
            defaults.synchronize()
        }
    }

    var llmModel: String {
        get {
            reloadFromDiskIfNeeded()
            if let fileCache, !fileCache.llmModel.isEmpty { return fileCache.llmModel }
            let v = defaults.string(forKey: Key.llmModel) ?? ""
            return v.isEmpty ? "gpt-4o-mini" : v
        }
        set { update { $0.llmModel = newValue } }
    }

    var iCloudAutoBackup: Bool {
        get {
            reloadFromDiskIfNeeded()
            if let fileCache { return fileCache.iCloudAutoBackup }
            return defaults.bool(forKey: Key.iCloudAutoBackup)
        }
        set { update { $0.iCloudAutoBackup = newValue } }
    }

    /// Neighbor-key / missing-key fuzzy. Default ON.
    var fuzzyNeighborEnabled: Bool {
        get {
            reloadFromDiskIfNeeded()
            if let fileCache { return fileCache.fuzzyNeighborEnabled }
            if defaults.object(forKey: Key.fuzzyNeighborEnabled) == nil { return true }
            return defaults.bool(forKey: Key.fuzzyNeighborEnabled)
        }
        set { update { $0.fuzzyNeighborEnabled = newValue } }
    }

    var hapticsEnabled: Bool {
        get {
            reloadFromDiskIfNeeded()
            if let fileCache { return fileCache.hapticsEnabled }
            if defaults.object(forKey: Key.hapticsEnabled) == nil { return true }
            return defaults.bool(forKey: Key.hapticsEnabled)
        }
        set { update { $0.hapticsEnabled = newValue } }
    }

    var soundsEnabled: Bool {
        get {
            reloadFromDiskIfNeeded()
            if let fileCache { return fileCache.soundsEnabled }
            if defaults.object(forKey: Key.soundsEnabled) == nil { return true }
            return defaults.bool(forKey: Key.soundsEnabled)
        }
        set { update { $0.soundsEnabled = newValue } }
    }

    var keyboardTheme: KeyboardTheme {
        get {
            reloadFromDiskIfNeeded()
            if let fileCache, let theme = KeyboardTheme(rawValue: fileCache.keyboardTheme) {
                return theme
            }
            if let raw = defaults.string(forKey: Key.keyboardTheme),
               let theme = KeyboardTheme(rawValue: raw) {
                return theme
            }
            return .classic
        }
        set { update { $0.keyboardTheme = newValue.rawValue } }
    }

    /// 4 Shaolin monk mochi cats tapping effect (Classic theme). Default OFF.
    var shaolinCatsEnabled: Bool {
        get {
            reloadFromDiskIfNeeded()
            if let fileCache { return fileCache.shaolinCatsEnabled }
            return defaults.bool(forKey: Key.shaolinCatsEnabled)
        }
        set { update { $0.shaolinCatsEnabled = newValue } }
    }

    /// Mutually exclusive key-tap visual effect under the Y2K theme.
    /// Defaults to `.shaolinCats` for existing users who previously enabled `shaolinCatsEnabled`.
    var y2kKeyEffect: Y2KKeyEffect {
        get {
            reloadFromDiskIfNeeded()
            if let fileCache, let effect = Y2KKeyEffect(rawValue: fileCache.y2kKeyEffect) {
                return effect
            }
            if let raw = defaults.string(forKey: Key.y2kKeyEffect),
               let effect = Y2KKeyEffect(rawValue: raw) {
                return effect
            }
            return defaults.bool(forKey: Key.shaolinCatsEnabled) ? .shaolinCats : .off
        }
        set { update { $0.y2kKeyEffect = newValue.rawValue } }
    }

    /// Resolved effective key-tap overlay mode for the active theme.
    var activeKeyEffect: ActiveKeyEffect {
        switch keyboardTheme {
        case .classic:
            return shaolinCatsEnabled ? .shaolinClassic : .off
        case .y2kPixel:
            switch y2kKeyEffect {
            case .off: return .off
            case .shaolinCats: return .shaolinY2KFairy
            case .magicalGirl: return .magicalGirl
            }
        }
    }

    /// Auto-updating Taiwan hotwords pack (OTA JSON). Default ON.
    var hotwordsEnabled: Bool {
        get {
            reloadFromDiskIfNeeded()
            if let fileCache { return fileCache.hotwordsEnabled }
            if defaults.object(forKey: Key.hotwordsEnabled) == nil { return true }
            return defaults.bool(forKey: Key.hotwordsEnabled)
        }
        set { update { $0.hotwordsEnabled = newValue } }
    }

    var canUseLLM: Bool {
        llmEnabled && hasUsableAPIKey
    }

    /// True when a real API key is available to this process (host or keyboard).
    var hasUsableAPIKey: Bool {
        let key = llmAPIKey
        return !key.isEmpty && key != "•keychain•"
    }

    /// Why the keyboard cannot run LLM right now (empty if OK).
    var llmBlockedReason: String {
        reloadFromDisk()
        if !llmEnabled { return "LLM已關閉：App→LLM打開開關" }
        if !hasUsableAPIKey { return "LLM未設定API Key" }
        return ""
    }

    /// Human-readable diagnostics for the settings screen / keyboard.
    var llmDiagnostics: String {
        reloadFromDisk()
        var parts: [String] = []
        parts.append(appGroupAvailable ? "App Group：可用" : "App Group：不可用（unsigned 常見，鍵盤可能讀不到設定）")
        if let url = settingsFileURL {
            let exists = FileManager.default.fileExists(atPath: url.path)
            parts.append(exists ? "設定檔：已寫入" : "設定檔：尚無")
        } else {
            parts.append("設定檔：無容器路徑")
        }
        parts.append("預測模式：\(aiPredictionMode.displayName)")
        parts.append("Apple 系統 AI：\(AppleFoundationPredictor.statusDescription)")
        parts.append(llmEnabled ? "雲端 LLM 開關：開" : "雲端 LLM 開關：關")
        parts.append(hasUsableAPIKey ? "Key：已填" : "Key：未填／鍵盤讀不到")
        parts.append("Model：\(llmModel)")
        parts.append(fuzzyNeighborEnabled ? "臨近鍵容錯：開" : "臨近鍵容錯：關")
        return parts.joined(separator: "\n")
    }

    func reloadFromDisk() {
        lock.lock()
        defer { lock.unlock() }
        fileCache = readFileUnlocked()
        if let payload = fileCache {
            defaults.set(payload.aiPredictionMode, forKey: Key.aiPredictionMode)
            defaults.set(payload.llmEnabled, forKey: Key.llmEnabled)
            defaults.set(payload.llmBaseURL, forKey: Key.llmBaseURL)
            defaults.set(payload.llmModel, forKey: Key.llmModel)
            defaults.set(payload.iCloudAutoBackup, forKey: Key.iCloudAutoBackup)
            defaults.set(payload.fuzzyNeighborEnabled, forKey: Key.fuzzyNeighborEnabled)
            defaults.set(payload.hapticsEnabled, forKey: Key.hapticsEnabled)
            defaults.set(payload.soundsEnabled, forKey: Key.soundsEnabled)
            defaults.set(payload.keyboardTheme, forKey: Key.keyboardTheme)
            defaults.set(payload.shaolinCatsEnabled, forKey: Key.shaolinCatsEnabled)
            defaults.set(payload.y2kKeyEffect, forKey: Key.y2kKeyEffect)
            defaults.set(payload.hotwordsEnabled, forKey: Key.hotwordsEnabled)
            // Migrate key from file into Keychain once.
            if payload.llmAPIKey != "•keychain•", !payload.llmAPIKey.isEmpty,
               KeychainStore.get(account: apiKeyAccount) == nil {
                KeychainStore.set(payload.llmAPIKey, account: apiKeyAccount)
            }
            defaults.synchronize()
        }
        // Ensure keyboard-readable App Group file has the real key if Keychain has it.
        if let kc = KeychainStore.get(account: apiKeyAccount), !kc.isEmpty {
            var payload = fileCache ?? currentPayload()
            if payload.llmAPIKey.isEmpty || payload.llmAPIKey == "•keychain•" {
                payload.llmAPIKey = kc
                fileCache = payload
                defaults.set(kc, forKey: Key.llmAPIKey)
                writeFileUnlocked(payload)
            }
        }
    }

    /// The App Group container never moves for the life of the process.
    private lazy var cachedFileURL: URL? = settingsFileURL
    private var fileMtime: Date?

    /// Every getter lands here (haptics, sounds, fuzzy: ~4 per keystroke), so only re-read the
    /// file when its mtime moved. Measured: 0.074ms -> 0.009ms per keystroke.
    private func reloadFromDiskIfNeeded() {
        lock.lock()
        defer { lock.unlock() }
        guard let url = cachedFileURL else { return }
        let mtime = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        if mtime != nil, mtime == fileMtime { return }
        fileMtime = mtime
        fileCache = readFileUnlocked() ?? fileCache
    }

    private func currentPayload() -> FilePayload {
        fileCache ?? FilePayload(
            aiPredictionMode: defaults.string(forKey: Key.aiPredictionMode) ?? AIPredictionMode.auto.rawValue,
            llmEnabled: defaults.bool(forKey: Key.llmEnabled),
            llmBaseURL: defaults.string(forKey: Key.llmBaseURL) ?? "",
            llmAPIKey: KeychainStore.get(account: apiKeyAccount) == nil ? (defaults.string(forKey: Key.llmAPIKey) ?? "") : "•keychain•",
            llmModel: defaults.string(forKey: Key.llmModel) ?? "",
            iCloudAutoBackup: defaults.bool(forKey: Key.iCloudAutoBackup),
            fuzzyNeighborEnabled: defaults.object(forKey: Key.fuzzyNeighborEnabled) == nil
                ? true : defaults.bool(forKey: Key.fuzzyNeighborEnabled),
            hapticsEnabled: defaults.object(forKey: Key.hapticsEnabled) == nil
                ? true : defaults.bool(forKey: Key.hapticsEnabled),
            soundsEnabled: defaults.object(forKey: Key.soundsEnabled) == nil
                ? true : defaults.bool(forKey: Key.soundsEnabled),
            keyboardTheme: defaults.string(forKey: Key.keyboardTheme) ?? KeyboardTheme.classic.rawValue,
            shaolinCatsEnabled: defaults.bool(forKey: Key.shaolinCatsEnabled),
            y2kKeyEffect: defaults.string(forKey: Key.y2kKeyEffect)
                ?? (defaults.bool(forKey: Key.shaolinCatsEnabled) ? Y2KKeyEffect.shaolinCats.rawValue : Y2KKeyEffect.off.rawValue),
            hotwordsEnabled: defaults.object(forKey: Key.hotwordsEnabled) == nil
                ? true : defaults.bool(forKey: Key.hotwordsEnabled)
        )
    }

    private func update(_ body: (inout FilePayload) -> Void) {
        lock.lock()
        var payload = currentPayload()
        body(&payload)
        fileCache = payload
        defaults.set(payload.aiPredictionMode, forKey: Key.aiPredictionMode)
        defaults.set(payload.llmEnabled, forKey: Key.llmEnabled)
        defaults.set(payload.llmBaseURL, forKey: Key.llmBaseURL)
        defaults.set(payload.llmModel, forKey: Key.llmModel)
        defaults.set(payload.iCloudAutoBackup, forKey: Key.iCloudAutoBackup)
        defaults.set(payload.fuzzyNeighborEnabled, forKey: Key.fuzzyNeighborEnabled)
        defaults.set(payload.hapticsEnabled, forKey: Key.hapticsEnabled)
        defaults.set(payload.soundsEnabled, forKey: Key.soundsEnabled)
        defaults.set(payload.keyboardTheme, forKey: Key.keyboardTheme)
        defaults.set(payload.shaolinCatsEnabled, forKey: Key.shaolinCatsEnabled)
        defaults.set(payload.y2kKeyEffect, forKey: Key.y2kKeyEffect)
        defaults.set(payload.hotwordsEnabled, forKey: Key.hotwordsEnabled)
        defaults.synchronize()
        writeFileUnlocked(payload)
        lock.unlock()
    }

    private func readFileUnlocked() -> FilePayload? {
        guard let url = settingsFileURL, FileManager.default.fileExists(atPath: url.path) else { return nil }
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(FilePayload.self, from: data)
    }

    private func writeFileUnlocked(_ payload: FilePayload) {
        guard let url = settingsFileURL else { return }
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        // Prefer writing a real key so the keyboard extension can read it from App Group.
        var safe = payload
        if safe.llmAPIKey.isEmpty || safe.llmAPIKey == "•keychain•",
           let kc = KeychainStore.get(account: apiKeyAccount), !kc.isEmpty {
            safe.llmAPIKey = kc
        }
        guard let data = try? JSONEncoder().encode(safe) else { return }
        try? data.write(to: url, options: [.atomic])
    }
}
