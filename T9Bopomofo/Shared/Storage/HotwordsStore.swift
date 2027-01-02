import Foundation

struct HotwordItem: Codable, Hashable, Sendable {
    /// Surface word (Traditional Chinese).
    let w: String
    /// Taiwan Bopomofo reading separated by single spaces.
    let r: String
    /// Relative frequency weight (clamped to 100...12_000 on load).
    let p: Int
}

struct HotwordsPack: Codable, Sendable {
    let schemaVersion: Int
    let version: String
    let updatedAt: String
    let entries: [HotwordItem]
}

enum HotwordsRefreshResult: Equatable, Sendable {
    case updated(version: String, count: Int)
    case upToDate(version: String, count: Int)
    case skipped
    case failed(String)
}

/// Manages the optional OTA Taiwan hotwords JSON pack stored in App Group.
///
/// Design goals:
/// - Zero disk I/O per keystroke (mtime-checked in-memory T9 index)
/// - Strict bounds (<= 512 KB, <= 2,000 entries, weight clamped 100...12_000)
/// - Never blocks typing; background refresh runs with short timeouts and ETag
/// - Works offline / without Full Access by reading whatever the host app cached
final class HotwordsStore: @unchecked Sendable {
    static let shared = HotwordsStore()
    static let backgroundTaskIdentifier = "com.jo1project.t9bopomofo.hotwords-refresh"
    static let refreshInterval: TimeInterval = 7 * 24 * 60 * 60
    static let retryBackoff: TimeInterval = 6 * 60 * 60
    static let maxBytes = 512 * 1024
    static let maxEntries = 2_000

    private static let candidateURLs: [URL] = [
        "https://t9.my1st123.pp.ua/data/hotwords_tw.json",
        "https://raw.githubusercontent.com/jo1project/t9bopomofo/main/site/data/hotwords_tw.json",
        "https://raw.githubusercontent.com/jo1project/t9bopomofo/feat/y2k-theme-and-english-punct/site/data/hotwords_tw.json",
    ].compactMap(URL.init(string:))

    private enum MetaKey {
        static let etag = "hotwords_etag_v1"
        static let lastCheck = "hotwords_last_check_v1"
        static let lastAttempt = "hotwords_last_attempt_v1"
        static let version = "hotwords_version_v1"
        static let count = "hotwords_count_v1"
        static let lastError = "hotwords_last_error_v1"
    }

    private let suite = "group.com.jo1project.t9bopomofo"
    private let defaults: UserDefaults
    private let lock = NSLock()
    private var byT9: [String: [LexiconEntry]] = [:]
    private var fileMtime: Date?
    private var cachedVersion: String = ""
    private var cachedCount: Int = 0
    private var isFetching = false

    private lazy var cachedFileURL: URL? = resolveFileURL()

    private init() {
        defaults = UserDefaults(suiteName: suite) ?? .standard
        cachedVersion = defaults.string(forKey: MetaKey.version) ?? ""
        cachedCount = defaults.integer(forKey: MetaKey.count)
        reloadFromDiskIfNeeded(force: true)
    }

    // MARK: - Diagnostics for Settings UI

    var currentVersion: String {
        reloadFromDiskIfNeeded()
        lock.lock()
        defer { lock.unlock() }
        return cachedVersion
    }

    var entryCount: Int {
        reloadFromDiskIfNeeded()
        lock.lock()
        defer { lock.unlock() }
        return cachedCount
    }

    var lastCheckedDate: Date? {
        defaults.object(forKey: MetaKey.lastCheck) as? Date
    }

    var statusSummary: String {
        reloadFromDiskIfNeeded()
        lock.lock()
        let ver = cachedVersion
        let count = cachedCount
        lock.unlock()
        if count > 0, !ver.isEmpty {
            return "目前詞包：\(ver)（\(count) 筆）"
        }
        if let err = defaults.string(forKey: MetaKey.lastError), !err.isEmpty {
            return "尚未下載（上次失敗：\(err)）"
        }
        return "尚未下載（開啟後會自動背景更新）"
    }

    // MARK: - Lookup API (used by InputEngine)

    func phrases(forPrefixOf digits: String, maxSpan: Int = 12) -> [(String, [LexiconEntry])] {
        guard AppSettings.shared.hotwordsEnabled, !digits.isEmpty else { return [] }
        reloadFromDiskIfNeeded()
        lock.lock()
        defer { lock.unlock() }
        guard !byT9.isEmpty else { return [] }

        var result: [(String, [LexiconEntry])] = []
        let upper = min(maxSpan, digits.count)
        for len in 1...upper {
            let span = String(digits.prefix(len))
            if let hits = byT9[span], !hits.isEmpty {
                result.append((span, hits))
            }
        }
        return result
    }

    func phrases(exact digits: String) -> [LexiconEntry] {
        guard AppSettings.shared.hotwordsEnabled, !digits.isEmpty else { return [] }
        reloadFromDiskIfNeeded()
        lock.lock()
        defer { lock.unlock() }
        return byT9[digits] ?? []
    }

    // MARK: - Silent Periodic Refresh

    func refreshIfNeeded(allowNetwork: Bool, force: Bool = false) async -> HotwordsRefreshResult {
        guard allowNetwork else { return .skipped }
        if !force, !AppSettings.shared.hotwordsEnabled { return .skipped }

        let now = Date()
        lock.lock()
        if isFetching {
            lock.unlock()
            return .skipped
        }
        let hasCache = cachedFileURL.map { FileManager.default.fileExists(atPath: $0.path) } ?? false
        if !force {
            if hasCache, let lastCheck = defaults.object(forKey: MetaKey.lastCheck) as? Date,
               now.timeIntervalSince(lastCheck) < Self.refreshInterval {
                lock.unlock()
                return .skipped
            }
            if let lastAttempt = defaults.object(forKey: MetaKey.lastAttempt) as? Date,
               now.timeIntervalSince(lastAttempt) < Self.retryBackoff {
                lock.unlock()
                return .skipped
            }
        }
        isFetching = true
        lock.unlock()

        defer {
            lock.lock()
            isFetching = false
            lock.unlock()
        }

        defaults.set(now, forKey: MetaKey.lastAttempt)
        let savedETag = force ? nil : defaults.string(forKey: MetaKey.etag)

        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 8
        config.timeoutIntervalForResource = 12
        let session = URLSession(configuration: config)
        defer { session.invalidateAndCancel() }

        var lastFailure = "無法連線"
        for url in Self.candidateURLs {
            var req = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 8)
            if let savedETag, !savedETag.isEmpty {
                req.setValue(savedETag, forHTTPHeaderField: "If-None-Match")
            }

            do {
                let (data, response) = try await session.data(for: req)
                guard let http = response as? HTTPURLResponse else {
                    lastFailure = "無效回應"
                    continue
                }
                if http.statusCode == 304, hasCache {
                    defaults.set(Date(), forKey: MetaKey.lastCheck)
                    defaults.removeObject(forKey: MetaKey.lastError)
                    reloadFromDiskIfNeeded(force: true)
                    lock.lock()
                    let ver = cachedVersion
                    let count = cachedCount
                    lock.unlock()
                    return .upToDate(version: ver, count: count)
                }
                guard http.statusCode == 200 else {
                    lastFailure = "HTTP \(http.statusCode)"
                    continue
                }
                guard data.count <= Self.maxBytes else {
                    lastFailure = "詞包超過大小限制"
                    continue
                }
                let pack = try JSONDecoder().decode(HotwordsPack.self, from: data)
                guard pack.schemaVersion == 1, !pack.entries.isEmpty else {
                    lastFailure = "詞包格式不符"
                    continue
                }

                let newIndex = Self.buildIndex(from: pack.entries)
                let loadedCount = newIndex.values.reduce(0) { $0 + $1.count }
                guard loadedCount > 0 else {
                    lastFailure = "無有效熱詞"
                    continue
                }

                writeFileAtomically(data)
                if let etag = http.value(forHTTPHeaderField: "ETag"), !etag.isEmpty {
                    defaults.set(etag, forKey: MetaKey.etag)
                } else {
                    defaults.removeObject(forKey: MetaKey.etag)
                }
                defaults.set(Date(), forKey: MetaKey.lastCheck)
                defaults.set(pack.version, forKey: MetaKey.version)
                defaults.set(loadedCount, forKey: MetaKey.count)
                defaults.removeObject(forKey: MetaKey.lastError)

                lock.lock()
                byT9 = newIndex
                cachedVersion = pack.version
                cachedCount = loadedCount
                fileMtime = cachedFileURL.flatMap {
                    (try? $0.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
                }
                lock.unlock()
                return .updated(version: pack.version, count: loadedCount)
            } catch {
                lastFailure = (error as? URLError)?.code == .timedOut ? "連線逾時" : "下載失敗"
                continue
            }
        }

        defaults.set(lastFailure, forKey: MetaKey.lastError)
        return .failed(lastFailure)
    }

    // MARK: - Disk Cache & Indexing

    private func resolveFileURL() -> URL? {
        if let groupURL = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: suite) {
            return groupURL
                .appendingPathComponent("SharedLibrary", isDirectory: true)
                .appendingPathComponent("hotwords_tw.json")
        }
        return FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("hotwords_tw.json")
    }

    private func writeFileAtomically(_ data: Data) {
        guard let url = cachedFileURL else { return }
        let dir = url.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try? data.write(to: url, options: [.atomic])
    }

    private func reloadFromDiskIfNeeded(force: Bool = false) {
        lock.lock()
        defer { lock.unlock() }
        guard let url = cachedFileURL else { return }
        guard FileManager.default.fileExists(atPath: url.path) else {
            if force {
                byT9 = [:]
                cachedCount = 0
                fileMtime = nil
            }
            return
        }
        let mtime = (try? url.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        if !force, mtime != nil, mtime == fileMtime { return }
        guard let data = try? Data(contentsOf: url),
              data.count <= Self.maxBytes,
              let pack = try? JSONDecoder().decode(HotwordsPack.self, from: data),
              pack.schemaVersion == 1 else {
            return
        }
        let rebuilt = Self.buildIndex(from: pack.entries)
        byT9 = rebuilt
        cachedVersion = pack.version
        cachedCount = rebuilt.values.reduce(0) { $0 + $1.count }
        fileMtime = mtime
    }

    private static func buildIndex(from items: [HotwordItem]) -> [String: [LexiconEntry]] {
        var grouped: [String: [LexiconEntry]] = [:]
        var seen = Set<String>()
        var kept = 0
        for item in items {
            guard kept < maxEntries else { break }
            let word = item.w.trimmingCharacters(in: .whitespacesAndNewlines)
            let reading = item.r.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !word.isEmpty, word.count <= 12, !reading.isEmpty else { continue }
            let dedupKey = word + "\t" + reading
            guard seen.insert(dedupKey).inserted else { continue }
            let encoded = SyllableCodec.encodeReading(reading)
            guard !encoded.digits.isEmpty else { continue }
            let clampedWeight = min(max(item.p, 100), 12_000)
            let entry = LexiconEntry(
                word: word,
                reading: reading,
                t9: encoded.digits,
                tones: encoded.tones,
                syllableLengths: encoded.syllableLengths,
                weight: clampedWeight
            )
            grouped[encoded.digits, default: []].append(entry)
            kept += 1
        }
        for key in grouped.keys {
            grouped[key]?.sort { $0.weight > $1.weight }
        }
        return grouped
    }
}
