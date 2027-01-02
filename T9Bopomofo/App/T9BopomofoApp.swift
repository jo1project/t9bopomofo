import SwiftUI
import UniformTypeIdentifiers
import BackgroundTasks

@main
struct T9BopomofoApp: App {
    @Environment(\.scenePhase) private var scenePhase

    init() {
        BGTaskScheduler.shared.register(
            forTaskWithIdentifier: HotwordsStore.backgroundTaskIdentifier,
            using: nil
        ) { task in
            guard let refreshTask = task as? BGAppRefreshTask else {
                task.setTaskCompleted(success: false)
                return
            }
            Self.handleHotwordsBackgroundRefresh(refreshTask)
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .onChange(of: scenePhase) { _, phase in
            switch phase {
            case .active:
                if AppSettings.shared.hotwordsEnabled {
                    Task.detached(priority: .utility) {
                        _ = await HotwordsStore.shared.refreshIfNeeded(allowNetwork: true, force: false)
                    }
                }
            case .background:
                Self.scheduleHotwordsBackgroundRefresh()
            default:
                break
            }
        }
    }

    static func scheduleHotwordsBackgroundRefresh() {
        guard AppSettings.shared.hotwordsEnabled else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: HotwordsStore.backgroundTaskIdentifier)
            return
        }
        let request = BGAppRefreshTaskRequest(identifier: HotwordsStore.backgroundTaskIdentifier)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 24 * 60 * 60)
        try? BGTaskScheduler.shared.submit(request)
    }

    private static func handleHotwordsBackgroundRefresh(_ task: BGAppRefreshTask) {
        scheduleHotwordsBackgroundRefresh()
        let work = Task.detached(priority: .utility) {
            let result = await HotwordsStore.shared.refreshIfNeeded(allowNetwork: true, force: false)
            switch result {
            case .updated, .upToDate, .skipped:
                return true
            case .failed:
                return false
            }
        }
        task.expirationHandler = {
            work.cancel()
        }
        Task {
            let ok = await work.value
            task.setTaskCompleted(success: ok)
        }
    }
}

struct RootView: View {
    var body: some View {
        TabView {
            SetupView()
                .tabItem { Label("啟用", systemImage: "keyboard") }
            KeyboardSettingsView()
                .tabItem { Label("設定", systemImage: "gearshape") }
            BackupView()
                .tabItem { Label("備份", systemImage: "externaldrive") }
            LLMSettingsView()
                .tabItem { Label("AI 聯想", systemImage: "sparkles") }
        }
    }
}

// MARK: - Setup

struct SetupView: View {
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Jo一個T9注音")
                        .font(.largeTitle.bold())
                    Text("T9 注音鍵盤。請依下列步驟啟用，並開啟「允許完整取用」以使用學習、備份與 LLM。")
                        .foregroundStyle(.secondary)

                    numbered("1", "打開「設定 → 一般 → 鍵盤 → 鍵盤」")
                    numbered("2", "新增鍵盤，選擇「Jo一個T9注音」")
                    numbered("3", "點進該鍵盤，開啟「允許完整取用」")
                    numbered("4", "在任意 App 切換到此鍵盤開始使用")

                    Group {
                        Text("功能摘要").font(.headline)
                        Text("• 選詞：libchewing 詞庫 + 自學排序；候選 ▼ 可展開")
                        Text("• 長按注音／標點：在原地左右滑即可切換選項")
                        Text("• 臨近鍵容錯：預設開啟；可於「設定」關閉")
                        Text("• AI 聯想：支援 Apple 系統 AI 離線預測與自訂 LLM（於「AI 聯想」分頁設定）")
                        Text("• 。點＝句號／長按標點；123 長按表情；空格/EN")
                        Text("• 英文：⇧ 點一下大寫下一個、再點 ⇪ 鎖定；下方新增 @ 與 .（長按 . 可拖曳選常用半形標點）")
                        Text("• 鍵盤風格：可於「設定 → 外觀」切換經典與 Y2K 紫粉像素風格")
                    }
                }
                .padding()
            }
            .navigationTitle("啟用說明")
        }
    }

    private func numbered(_ n: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text(n)
                .font(.headline)
                .frame(width: 24, height: 24)
                .background(Circle().fill(Color.accentColor.opacity(0.15)))
            Text(text)
        }
    }
}

// MARK: - Keyboard settings

struct KeyboardSettingsView: View {
    @State private var fuzzyOn = AppSettings.shared.fuzzyNeighborEnabled
    @State private var hotwordsOn = AppSettings.shared.hotwordsEnabled
    @State private var hotwordsStatus = HotwordsStore.shared.statusSummary
    @State private var hotwordsChecking = false
    @State private var hapticsOn = AppSettings.shared.hapticsEnabled
    @State private var soundsOn = AppSettings.shared.soundsEnabled
    @State private var selectedTheme = AppSettings.shared.keyboardTheme
    @State private var shaolinCatsOn = AppSettings.shared.shaolinCatsEnabled
    @State private var y2kKeyEffect = AppSettings.shared.y2kKeyEffect

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Toggle("臨近鍵容錯", isOn: $fuzzyOn)
                        .onChange(of: fuzzyOn) { _, v in
                            AppSettings.shared.fuzzyNeighborEnabled = v
                        }
                    Text("關閉後只保留精確匹配。預設開啟。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("輸入")
                }

                Section {
                    Toggle("自動更新台灣熱門詞彙", isOn: $hotwordsOn)
                        .onChange(of: hotwordsOn) { _, v in
                            AppSettings.shared.hotwordsEnabled = v
                            T9BopomofoApp.scheduleHotwordsBackgroundRefresh()
                            if v && HotwordsStore.shared.entryCount == 0 {
                                checkHotwordsUpdate(force: false)
                            }
                        }
                    HStack {
                        Text("狀態")
                        Spacer()
                        Text(hotwordsStatus)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.trailing)
                    }
                    Button(hotwordsChecking ? "檢查中…" : "立即檢查更新") {
                        checkHotwordsUpdate(force: true)
                    }
                    .disabled(hotwordsChecking)
                    Text("每週自動於背景更新公開台灣熱門詞彙檔（免更新 App），僅下載公開詞庫、不上傳任何個人輸入內容。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("網路熱門詞彙")
                }

                Section {
                    Toggle("按鍵音效", isOn: $soundsOn)
                        .onChange(of: soundsOn) { _, v in
                            AppSettings.shared.soundsEnabled = v
                            if v { KeyboardSounds.keyTap() }
                        }
                    Toggle("按鍵震動（觸覺回饋）", isOn: $hapticsOn)
                        .onChange(of: hapticsOn) { _, v in
                            AppSettings.shared.hapticsEnabled = v
                            if v { KeyboardHaptics.keyTap() }
                        }
                    Button("點我測試音效與震動") {
                        KeyboardHaptics.keyTap()
                        KeyboardSounds.keyTap()
                    }
                    Text("iOS 第三方鍵盤需開啟「允許完整取用」才能在鍵盤中播放音效與觸覺震動；同時請確認系統「設定 → 聲音與觸覺回饋 → 系統觸覺回饋」已開啟。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("回饋")
                }

                Section("外觀") {
                    ForEach(KeyboardTheme.allCases) { theme in
                        Button {
                            selectedTheme = theme
                            AppSettings.shared.keyboardTheme = theme
                            KeyboardHaptics.keyTap()
                            KeyboardSounds.modifier()
                        } label: {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(theme.displayName)
                                        .foregroundStyle(.primary)
                                    Text(theme.subtitle)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if selectedTheme == theme {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(theme == .y2kPixel ? Color(red: 0.95, green: 0.30, blue: 0.65) : Color.accentColor)
                                } else {
                                    Image(systemName: "circle")
                                        .foregroundStyle(.tertiary)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }

                    ThemePreviewCard(theme: selectedTheme)
                        .listRowInsets(EdgeInsets(top: 10, leading: 12, bottom: 10, trailing: 12))

                    Text("切換後，回到鍵盤時會自動套用至注音、英文、數字與符號鍵盤。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)

                    if selectedTheme == .classic {
                        Toggle("少林貓敲鍵特效", isOn: $shaolinCatsOn)
                            .onChange(of: shaolinCatsOn) { _, v in
                                AppSettings.shared.shaolinCatsEnabled = v
                                if v { KeyboardHaptics.keyTap() }
                            }
                        Text("打字時由 4 色少林袈裟貓以拳腳與折凳敲擊按鍵，連點或長按刪除最多 4 隻四面圍毆（預設關閉）。")
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    } else {
                        VStack(alignment: .leading, spacing: 8) {
                            Text("按鍵特效")
                                .font(.subheadline)
                            Picker("按鍵特效", selection: $y2kKeyEffect) {
                                ForEach(Y2KKeyEffect.allCases) { effect in
                                    Text(effect.displayName).tag(effect)
                                }
                            }
                            .pickerStyle(.segmented)
                            .onChange(of: y2kKeyEffect) { _, v in
                                AppSettings.shared.y2kKeyEffect = v
                                if v != .off { KeyboardHaptics.keyTap() }
                            }
                        }
                        .padding(.vertical, 2)
                        Text(y2kEffectFootnote)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("鍵盤設定")
            .onAppear {
                AppSettings.shared.reloadFromDisk()
                fuzzyOn = AppSettings.shared.fuzzyNeighborEnabled
                hotwordsOn = AppSettings.shared.hotwordsEnabled
                hotwordsStatus = HotwordsStore.shared.statusSummary
                hapticsOn = AppSettings.shared.hapticsEnabled
                soundsOn = AppSettings.shared.soundsEnabled
                selectedTheme = AppSettings.shared.keyboardTheme
                shaolinCatsOn = AppSettings.shared.shaolinCatsEnabled
                y2kKeyEffect = AppSettings.shared.y2kKeyEffect
                KeyboardChrome.ensurePixelFontRegistered()
                KeyboardChrome.ensureCandidateFontRegistered()
                KeyboardHaptics.prepare()
            }
        }
    }

    private var y2kEffectFootnote: String {
        switch y2kKeyEffect {
        case .off:
            return "Y2K 主題可在「少林貓咪」與「少女魔法」中擇一啟用，或全部關閉（預設關閉）。"
        case .shaolinCats:
            return "Y2K 蝴蝶仙子造型：4 色貓咪換穿大蝴蝶翅膀粉色蕾絲洋裝敲鍵，連點或長按刪除最多 4 隻圍毆並飄出粉紅愛心。"
        case .magicalGirl:
            return "千禧像素少女魔法：單擊輕量綻放粉紫／香檳金／冰藍像素星芒與愛心不擋字；連點或長按刪除爆發星星鑰匙、蕾絲愛心盒、天使羽翼、彎月與月紋蝶。"
        }
    }

    private func checkHotwordsUpdate(force: Bool) {
        hotwordsChecking = true
        hotwordsStatus = "檢查更新中…"
        Task {
            let result = await HotwordsStore.shared.refreshIfNeeded(allowNetwork: true, force: force)
            await MainActor.run {
                hotwordsChecking = false
                switch result {
                case .updated(let version, let count):
                    hotwordsStatus = "已更新至 \(version)（\(count) 筆）"
                case .upToDate(let version, let count):
                    hotwordsStatus = "已是最新：\(version)（\(count) 筆）"
                case .skipped:
                    hotwordsStatus = HotwordsStore.shared.statusSummary
                case .failed(let message):
                    hotwordsStatus = "更新失敗：\(message)"
                }
            }
        }
    }
}

// MARK: - Theme Preview Card

private struct ThemePreviewCard: View {
    let theme: KeyboardTheme
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        let isY2K = (theme == .y2kPixel)
        let isDark = (colorScheme == .dark)
        VStack(spacing: 5) {
            // Mini candidate bar (Classic: system font; Y2K: Pop Gothic)
            HStack(spacing: 8) {
                Text("你好")
                    .font(isY2K ? .custom(KeyboardChrome.y2kCandidateFontPostScriptName, size: 13) : .system(size: 13, weight: .semibold))
                    .foregroundStyle(isY2K ? Color(red: 0.29, green: 0.10, blue: 0.36) : Color.primary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(
                        RoundedRectangle(cornerRadius: isY2K ? 5 : 7, style: .continuous)
                            .fill(isY2K ? Color(red: 1.0, green: 0.96, blue: 0.99) : (isDark ? Color(red: 0.23, green: 0.24, blue: 0.27) : Color.white))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: isY2K ? 5 : 7, style: .continuous)
                            .stroke(isY2K ? Color(red: 0.95, green: 0.30, blue: 0.65) : (isDark ? Color.white.opacity(0.12) : Color.black.opacity(0.08)), lineWidth: isY2K ? 1.2 : 0.75)
                    )
                Text("今天  可愛")
                    .font(isY2K ? .custom(KeyboardChrome.y2kCandidateFontPostScriptName, size: 13) : .system(size: 13, weight: .regular))
                    .foregroundStyle(isY2K ? Color(red: 0.29, green: 0.10, blue: 0.36) : Color.secondary)
                Spacer()
                if isY2K {
                    Text("♥")
                        .font(.system(size: 12))
                        .foregroundStyle(Color(red: 0.95, green: 0.30, blue: 0.65))
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(
                RoundedRectangle(cornerRadius: isY2K ? 5 : 8, style: .continuous)
                    .fill(isY2K ? Color(red: 0.97, green: 0.93, blue: 1.0) : Color.clear)
            )
            .overlay(
                RoundedRectangle(cornerRadius: isY2K ? 5 : 8, style: .continuous)
                    .stroke(isY2K ? Color(red: 0.62, green: 0.47, blue: 0.79) : Color.clear, lineWidth: 1)
            )

            // Mini key row
            HStack(spacing: 4) {
                previewKey("注", role: .mode, isY2K: isY2K, isDark: isDark)
                previewKey("ㄅㄉㄚ", role: .input, isY2K: isY2K, isDark: isDark, flex: 1.7)
                previewKey("@", role: .input, isY2K: isY2K, isDark: isDark)
                previewKey(".", role: .input, isY2K: isY2K, isDark: isDark)
                previewKey("123", role: .function, isY2K: isY2K, isDark: isDark)
                previewKey("↵", role: .action, isY2K: isY2K, isDark: isDark)
            }
        }
        .padding(8)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(isY2K
                      ? Color(red: 0.90, green: 0.84, blue: 0.97)
                      : (isDark ? Color(red: 0.118, green: 0.122, blue: 0.133) : Color(red: 0.820, green: 0.835, blue: 0.859)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .stroke(isY2K ? Color(red: 0.54, green: 0.33, blue: 0.61) : Color.clear, lineWidth: 1.2)
        )
    }

    private enum KeyRole { case input, mode, function, action }

    @ViewBuilder
    private func previewKey(_ label: String, role: KeyRole, isY2K: Bool, isDark: Bool, flex: CGFloat = 1) -> some View {
        let fill: Color = {
            if !isY2K {
                switch role {
                case .input: return isDark ? Color(red: 0.290, green: 0.298, blue: 0.322) : Color.white
                case .mode, .function: return isDark ? Color(red: 0.188, green: 0.196, blue: 0.220) : Color(red: 0.706, green: 0.733, blue: 0.776)
                case .action: return Color(red: 0.878, green: 0.427, blue: 0.133)
                }
            }
            switch role {
            case .input: return Color(red: 1.0, green: 0.92, blue: 0.96)
            case .mode: return Color(red: 0.85, green: 0.72, blue: 0.96)
            case .function: return Color(red: 1.0, green: 0.70, blue: 0.87)
            case .action: return Color(red: 0.95, green: 0.30, blue: 0.65)
            }
        }()
        let ledge: Color = {
            if isY2K { return .clear }
            switch role {
            case .input: return isDark ? Color(red: 0.063, green: 0.067, blue: 0.078) : Color(red: 0.545, green: 0.573, blue: 0.620)
            case .mode, .function: return isDark ? Color(red: 0.071, green: 0.075, blue: 0.086) : Color(red: 0.494, green: 0.525, blue: 0.580)
            case .action: return isDark ? Color(red: 0.541, green: 0.220, blue: 0.031) : Color(red: 0.659, green: 0.294, blue: 0.063)
            }
        }()
        let border: Color = {
            switch role {
            case .input: return Color(red: 0.54, green: 0.33, blue: 0.61)
            case .mode: return Color(red: 0.48, green: 0.30, blue: 0.62)
            case .function: return Color(red: 0.61, green: 0.29, blue: 0.52)
            case .action: return Color(red: 0.54, green: 0.10, blue: 0.35)
            }
        }()
        let textColor: Color = role == .action
            ? .white
            : (isY2K ? Color(red: 0.29, green: 0.10, blue: 0.36) : (isDark ? Color(white: 0.95) : Color(red: 0.067, green: 0.094, blue: 0.153)))

        Text(label)
            .font(isY2K && label != "↵"
                  ? .custom(KeyboardChrome.pixelFontPostScriptName, size: 12)
                  : .system(size: 12, weight: role == .action ? .semibold : .regular))
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .foregroundStyle(textColor)
            .frame(maxWidth: .infinity)
            .frame(height: 30)
            .background(
                ZStack {
                    if !isY2K {
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(ledge)
                            .offset(y: 1)
                    }
                    RoundedRectangle(cornerRadius: isY2K ? 4 : 6, style: .continuous)
                        .fill(fill)
                }
            )
            .overlay(
                RoundedRectangle(cornerRadius: isY2K ? 4 : 6, style: .continuous)
                    .stroke(isY2K ? border : Color.clear, lineWidth: isY2K ? 1.2 : 0)
            )
            .layoutPriority(flex > 1 ? 1 : 0)
    }
}

// MARK: - Backup

struct BackupView: View {
    @State private var lexicon = UserLexicon()
    @State private var status = ""
    @State private var autoICloud = AppSettings.shared.iCloudAutoBackup
    @State private var exportItem: BackupDocument?
    @State private var showExporter = false
    @State private var showImporter = false

    var body: some View {
        NavigationStack {
            Form {
                Section("本機詞庫") {
                    Text(lexicon.statsSummary)
                        .foregroundStyle(.secondary)
                    Button("重新整理統計") {
                        lexicon = UserLexicon()
                        status = "已重新載入"
                    }
                }
                Section("檔案備份") {
                    Button("匯出 JSON…") {
                        if let data = try? lexicon.exportJSON() {
                            exportItem = BackupDocument(data: data)
                            showExporter = true
                        } else {
                            status = "匯出失敗"
                        }
                    }
                    Button("匯入並合併…") { showImporter = true }
                    Text("可存到「檔案」App／iCloud Drive，換機時再匯入。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                Section("iCloud（需正式簽名＋開啟 iCloud）") {
                    Toggle("上屏時自動寫入 iCloud KVS", isOn: $autoICloud)
                        .onChange(of: autoICloud) { _, v in
                            AppSettings.shared.iCloudAutoBackup = v
                        }
                    Button("立即備份到 iCloud") {
                        status = lexicon.backupToiCloud() ? "已要求同步" : "備份失敗"
                    }
                    Button("從 iCloud 還原（合併）") {
                        status = lexicon.restoreFromiCloud(merge: true) ? "已還原並合併" : "沒有可用備份"
                        lexicon = UserLexicon()
                    }
                }
                if !status.isEmpty {
                    Section("狀態") { Text(status) }
                }
            }
            .navigationTitle("詞庫備份")
            .fileExporter(
                isPresented: $showExporter,
                document: exportItem,
                contentType: .json,
                defaultFilename: "t9bopomofo-lexicon"
            ) { result in
                switch result {
                case .success: status = "匯出完成"
                case .failure(let e): status = "匯出錯誤：\(e.localizedDescription)"
                }
            }
            .fileImporter(isPresented: $showImporter, allowedContentTypes: [.json]) { result in
                switch result {
                case .success(let url):
                    do {
                        let accessed = url.startAccessingSecurityScopedResource()
                        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                        let data = try Data(contentsOf: url)
                        _ = try lexicon.importJSON(data, merge: true)
                        lexicon = UserLexicon()
                        status = "匯入合併完成"
                    } catch {
                        status = "匯入失敗：\(error.localizedDescription)"
                    }
                case .failure(let e):
                    status = "匯入錯誤：\(e.localizedDescription)"
                }
            }
        }
    }
}

struct BackupDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data

    init(data: Data) { self.data = data }
    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

// MARK: - LLM (bring your own key)

struct LLMSettingsView: View {
    @State private var predictionMode = AppSettings.shared.aiPredictionMode
    @State private var enabled = AppSettings.shared.llmEnabled
    @State private var provider = LLMProviderPreset.matching(baseURL: AppSettings.shared.llmBaseURL)
    @State private var baseURL = AppSettings.shared.llmBaseURL
    @State private var apiKey = AppSettings.shared.llmAPIKey
    @State private var model = AppSettings.shared.llmModel
    @State private var appleStatus = AppleFoundationPredictor.statusDescription
    @State private var appleTestStatus = ""
    @State private var testStatus = ""
    @State private var diagnostics = AppSettings.shared.llmDiagnostics

    var body: some View {
        NavigationStack {
            Form {
                Section("預測來源") {
                    Picker("模式", selection: $predictionMode) {
                        ForEach(AIPredictionMode.allCases) { m in
                            Text(m.displayName).tag(m)
                        }
                    }
                    .onChange(of: predictionMode) { _, v in
                        AppSettings.shared.aiPredictionMode = v
                        diagnostics = AppSettings.shared.llmDiagnostics
                    }
                    Text(predictionMode.note)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section("Apple 系統 AI（裝置端離線）") {
                    HStack {
                        Text("狀態")
                        Spacer()
                        Text(appleStatus)
                            .font(.footnote)
                            .foregroundStyle(AppleFoundationPredictor.isAvailable ? Color.green : Color.secondary)
                            .multilineTextAlignment(.trailing)
                    }
                    Button("測試 Apple AI 聯想「今天天氣」") {
                        appleTestStatus = "推論中…"
                        Task {
                            let result = await AppleFoundationPredictor.shared.suggestDetailed(after: "今天天氣", limit: 5, bypassCache: true)
                            await MainActor.run {
                                if result.words.isEmpty {
                                    appleTestStatus = "無法取得建議：\(result.errorMessage ?? "未知原因")"
                                } else {
                                    appleTestStatus = result.words.joined(separator: "、")
                                }
                            }
                        }
                    }
                    .disabled(!AppleFoundationPredictor.isAvailable)
                    if !appleTestStatus.isEmpty {
                        Text(appleTestStatus)
                            .font(.footnote)
                    }
                    Text("支援 iOS 26 以上且已啟用 Apple Intelligence 的機型，免 API Key、全離線。打字選詞後會自動顯示淺藍 ✦ 聯想；遇到安全審查或暫時無法推論時會靜默維持本機預測。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }

                Section {
                    Toggle("啟用雲端 LLM 聯想", isOn: $enabled)
                        .onChange(of: enabled) { _, v in
                            AppSettings.shared.llmEnabled = v
                            diagnostics = AppSettings.shared.llmDiagnostics
                        }
                    Text("適用於不支援 Apple Intelligence 的機型或選擇「僅自訂雲端 LLM」時。需鍵盤開啟「允許完整取用」。")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                } header: {
                    Text("自訂雲端 LLM（選用）")
                }

                Group {
                    Section("服務商") {
                        Picker("API", selection: $provider) {
                            ForEach(LLMProviderPreset.allCases) { p in
                                Text(p.title).tag(p)
                            }
                        }
                        .onChange(of: provider) { _, p in
                            applyProvider(p)
                        }
                        Text(provider.note)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                    }
                    Section("OpenAI 相容 API") {
                        TextField("Base URL", text: $baseURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onChange(of: baseURL) { _, v in
                                AppSettings.shared.llmBaseURL = v
                                diagnostics = AppSettings.shared.llmDiagnostics
                            }
                        SecureField("API Key（必填）", text: $apiKey)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onChange(of: apiKey) { _, v in
                                AppSettings.shared.llmAPIKey = v
                                diagnostics = AppSettings.shared.llmDiagnostics
                            }
                        TextField("Model", text: $model)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .onChange(of: model) { _, v in
                                AppSettings.shared.llmModel = v
                                diagnostics = AppSettings.shared.llmDiagnostics
                            }
                    }
                    Section("診斷（鍵盤讀得到嗎）") {
                        Text(diagnostics)
                            .font(.footnote)
                            .foregroundStyle(.secondary)
                        if !AppSettings.shared.appGroupAvailable {
                            Text("若顯示 App Group 不可用：請改用 Xcode 開發者簽名安裝，不要只重裝 unsigned IPA。")
                                .font(.footnote)
                                .foregroundStyle(.orange)
                        }
                        Button("重新檢查") { reloadLocal() }
                    }
                    Section {
                        Button("測試雲端 LLM 聯想「你好」") {
                            testStatus = "請求中…"
                            Task {
                                let result = await LLMPredictor.shared.suggestDetailed(after: "你好", limit: 5, bypassCache: true)
                                await MainActor.run {
                                    if result.words.isEmpty {
                                        testStatus = "失敗：\(result.errorMessage ?? "未知錯誤")"
                                    } else {
                                        testStatus = result.words.joined(separator: "、")
                                    }
                                }
                            }
                        }
                        if !testStatus.isEmpty {
                            Text(testStatus)
                        }
                    }
                }
            }
            .navigationTitle("AI 預測")
            .onAppear {
                reloadLocal()
            }
        }
    }

    private func reloadLocal() {
        AppSettings.shared.reloadFromDisk()
        predictionMode = AppSettings.shared.aiPredictionMode
        appleStatus = AppleFoundationPredictor.statusDescription
        enabled = AppSettings.shared.llmEnabled
        baseURL = AppSettings.shared.llmBaseURL
        apiKey = AppSettings.shared.llmAPIKey
        model = AppSettings.shared.llmModel
        provider = LLMProviderPreset.matching(baseURL: baseURL)
        diagnostics = AppSettings.shared.llmDiagnostics
    }

    private func applyProvider(_ p: LLMProviderPreset) {
        if let url = p.exampleBaseURL {
            baseURL = url
            AppSettings.shared.llmBaseURL = url
        }
        if let m = p.exampleModel {
            model = m
            AppSettings.shared.llmModel = m
        }
        diagnostics = AppSettings.shared.llmDiagnostics
        if p == .custom {
            testStatus = "自訂：請自行填 Base URL／Model／Key"
        } else {
            testStatus = "已填 \(p.title) 範例，請貼上該服務的 API Key"
        }
    }
}
