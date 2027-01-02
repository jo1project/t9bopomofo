import Foundation
import Combine

/// Keyboard-facing input engine: Swift T9 matcher over the chewing-derived lexicon.
@MainActor
final class InputEngine: ObservableObject {
    @Published private(set) var composingDigits: String = ""
    @Published private(set) var composingTones: String = ""
    @Published private(set) var candidates: [Candidate] = []
    @Published private(set) var preeditDisplay: String = ""
    @Published private(set) var lastCommitted: String = ""
    /// Shown in candidate bar when idle (LLM loading / errors / hints).
    @Published private(set) var predictionStatus: String = ""

    private let lexicon = DictionaryLoader()
    private let userLexicon: UserLexicon
    private let hotwords = HotwordsStore.shared
    private var ngram: MappedNGram?
    /// Each tone key press, tagged with `composingDigits.count` at the moment it was pressed —
    /// lets tone scoring match a press to the exact syllable it was meant for (by digit
    /// position) instead of assuming presses arrive in strict per-syllable left-to-right order.
    private var toneMarks: [(digits: Int, tone: Character)] = []
    /// Zhuyin symbol the user long-pressed at each composing-digit position (e.g. ㄅ rather than
    /// ㄉ/ㄚ on key 1). Candidates that read differently at that position are dropped.
    private var exactTokens: [Int: Character] = [:]
    /// One chunk committed by partial selection during the current composition run: the text
    /// sent to the document plus the buffer slice (digits / tone marks / exact tokens) it
    /// consumed. Kept so `backspace()` can un-commit once the user deletes past the start of
    /// the remaining input — the consumed buffer comes back and the caller deletes the text.
    private struct CommittedChunk {
        let text: String
        let reading: String
        let digits: String
        let toneMarks: [(digits: Int, tone: Character)]
        let exactTokens: [Int: Character]
    }
    /// Chunks committed so far in the current run (front → back). Non-empty means the user is
    /// mid-run on continuous input: text is already in the document, digits may still be typing.
    private var committedChunks: [CommittedChunk] = []
    /// `lastCommitted` as it was before this run's first partial selection, so un-committing
    /// back to zero chunks restores the pre-run bigram context.
    private var runBaseCommitted = ""
    /// The bar's 12. It started at 40, but every commit's collapse reset it to 12; the expanded
    /// panel raises it to 240 so rare chars still appear there without exceeding keyboard memory limits.
    private var candidateLimit = 12
    private var llmTask: Task<Void, Never>?
    private var lastPredictionContext: String = ""

    /// Fired on main when candidates change (e.g. async LLM).
    var onCandidatesChanged: (() -> Void)?

    init(userLexicon: UserLexicon = UserLexicon()) {
        self.userLexicon = userLexicon
    }

    func setCandidateLimit(_ limit: Int) {
        candidateLimit = max(8, limit)
        refreshSwiftCandidates()
    }

    /// DictionaryLoader.loadFromBundle() just memory-maps lexicon.bin — nothing is decoded
    /// until a query reads a bucket — so this is cheap enough to call synchronously here.
    func prepare(bundle: Bundle = .main) {
        ngram = MappedNGram.loadFromBundle(bundle: bundle)
        if (try? lexicon.loadFromBundle(bundle: bundle)) == nil {
            let fm = FileManager.default
            let dirs = [
                URL(fileURLWithPath: "Resources/chewing"),
                URL(fileURLWithPath: "../Resources/chewing"),
                URL(fileURLWithPath: "../../Resources/chewing"),
            ]
            for dir in dirs where fm.fileExists(atPath: dir.path) {
                if ngram == nil {
                    ngram = MappedNGram(url: dir.appendingPathComponent("ngram.bin"))
                }
                let urls = ["taiwan_phrases.dict.yaml", "chewing_base.dict.yaml"]
                    .map { dir.appendingPathComponent($0) }
                    .filter { fm.fileExists(atPath: $0.path) }
                if !urls.isEmpty {
                    try? lexicon.load(from: urls)
                    break
                }
            }
        }
        refreshSwiftCandidates()
    }

    func load(from urls: [URL]) throws {
        try lexicon.load(from: urls)
        refreshSwiftCandidates()
    }

    var isComposing: Bool {
        !composingDigits.isEmpty || !composingTones.isEmpty || !committedChunks.isEmpty
    }

    /// Text already committed during this composition run (concatenation of the partial
    /// selections). Shown as the head of the preedit so the user sees what has been sent.
    var preeditCommitted: String { committedChunks.map(\.text).joined() }

    func tapT9Key(_ key: Character) {
        composingDigits.append(key)
        refreshSwiftCandidates()
    }

    func tapTone(_ tone: Character) {
        // A second tone press with no digits typed in between targets the same syllable
        // (the user changed their mind) — replace rather than stack a second mark on it.
        if let last = toneMarks.last, last.digits == composingDigits.count {
            toneMarks.removeLast()
        }
        toneMarks.append((digits: composingDigits.count, tone: tone))
        composingTones = String(toneMarks.map(\.tone))
        refreshSwiftCandidates()
    }

    func tapExactToken(_ token: Character, zhuyin: Character) {
        if let key = T9KeyMap.tokenToKey[token] {
            exactTokens[composingDigits.count] = zhuyin
            composingDigits.append(key)
        }
        refreshSwiftCandidates()
    }

    /// Pops a tone mark, then a composing digit. Once both are exhausted, un-commits the last
    /// partial selection instead: the digits/tones/tokens it consumed return to the buffer.
    /// - Returns: the document text the caller must delete when a chunk was un-committed (its
    ///   text is already in the document), nil when the engine handled the backspace internally.
    @discardableResult
    func backspace() -> String? {
        var uncommitted: String?
        if !toneMarks.isEmpty {
            toneMarks.removeLast()
            composingTones = String(toneMarks.map(\.tone))
        } else if !composingDigits.isEmpty {
            composingDigits.removeLast()
            exactTokens[composingDigits.count] = nil
        } else if let chunk = committedChunks.popLast() {
            // Backspace walked back past the start of the remaining input: give the chunk's
            // buffer back (positions are still valid — everything after it was deleted first).
            composingDigits = chunk.digits + composingDigits
            toneMarks = chunk.toneMarks + toneMarks
            composingTones = String(toneMarks.map(\.tone))
            for (pos, zh) in chunk.exactTokens { exactTokens[pos] = zh }
            lastCommitted = committedChunks.last?.text ?? runBaseCommitted
            if committedChunks.isEmpty { runBaseCommitted = "" }
            uncommitted = chunk.text
        }
        refreshSwiftCandidates()
        return uncommitted
    }

    func clearComposing() {
        composingDigits = ""
        composingTones = ""
        toneMarks = []
        exactTokens = [:]
        committedChunks = []
        runBaseCommitted = ""
        candidates = []
        preeditDisplay = ""
    }

    func selectCandidate(_ candidate: Candidate) -> String {
        // Next-word suggestions (local / LLM) are not lexicon candidates.
        if candidate.source == .prediction || candidate.source == .llm
            || candidate.id.hasPrefix("pred-") || candidate.id.hasPrefix("llm-") {
            return commitSuggestion(candidate.text)
        }
        // Partial-span candidate during continuous input: commit just its span and keep the
        // unconsumed digits composing, so word-by-word selection survives long runs.
        if candidate.coverage > 0, candidate.coverage < composingDigits.count {
            return commitPartial(candidate)
        }
        var learnedPhrase: (word: String, reading: String)?
        if candidate.coverage > 0, !committedChunks.isEmpty, !candidate.reading.isEmpty {
            let chunkReadings = committedChunks.map(\.reading)
            if chunkReadings.allSatisfy({ !$0.isEmpty }) {
                let fullWord = committedChunks.map(\.text).joined() + candidate.text
                let fullReading = (chunkReadings + [candidate.reading]).joined(separator: " ")
                learnedPhrase = (fullWord, fullReading)
            }
        }
        return commitSuggestion(candidate.text, learnedPhrase: learnedPhrase)
    }

    /// Commits a candidate that covers only the first `coverage` digits of the buffer: the
    /// remainder stays composing and re-ranks. Tone marks pressed at ≤ coverage digits (they
    /// anchored a consumed syllable) go with the chunk; the rest shift down by `coverage`.
    /// Long-pressed exact tokens below the boundary shift the same way.
    private func commitPartial(_ candidate: Candidate) -> String {
        let coverage = candidate.coverage
        let consumedDigits = String(composingDigits.prefix(coverage))

        var consumedMarks: [(digits: Int, tone: Character)] = []
        var keptMarks: [(digits: Int, tone: Character)] = []
        for mark in toneMarks {
            if mark.digits <= coverage {
                consumedMarks.append(mark)
            } else {
                keptMarks.append((digits: mark.digits - coverage, tone: mark.tone))
            }
        }
        var consumedTokens: [Int: Character] = [:]
        var keptTokens: [Int: Character] = [:]
        for (pos, zh) in exactTokens {
            if pos < coverage { consumedTokens[pos] = zh } else { keptTokens[pos - coverage] = zh }
        }

        committedChunks.append(CommittedChunk(
            text: candidate.text,
            reading: candidate.reading,
            digits: consumedDigits,
            toneMarks: consumedMarks,
            exactTokens: consumedTokens
        ))
        if committedChunks.count == 1 { runBaseCommitted = lastCommitted }

        composingDigits = String(composingDigits.dropFirst(coverage))
        toneMarks = keptMarks
        composingTones = String(toneMarks.map(\.tone))
        exactTokens = keptTokens

        userLexicon.recordCommit(candidate.text, previous: lastCommitted.isEmpty ? nil : lastCommitted)
        lastCommitted = candidate.text
        refreshSwiftCandidates()
        return candidate.text
    }

    /// Writes pending user-dictionary changes; the keyboard is going away.
    func flushUserLexicon() { userLexicon.flush() }

    private func commitSuggestion(_ text: String, learnedPhrase: (word: String, reading: String)? = nil) -> String {
        guard !text.isEmpty else { return "" }
        if let learnedPhrase {
            userLexicon.recordPhrase(
                word: learnedPhrase.word,
                reading: learnedPhrase.reading,
                previous: runBaseCommitted.isEmpty ? nil : runBaseCommitted
            )
        }
        userLexicon.recordCommit(text, previous: lastCommitted.isEmpty ? nil : lastCommitted)
        lastCommitted = text
        lastPredictionContext = text
        clearComposing()
        applyLocalPredictions(after: text)
        return text
    }

    private func applyLocalPredictions(after anchor: String) {
        guard !anchor.isEmpty else {
            candidates = []
            onCandidatesChanged?()
            return
        }
        var out: [Candidate] = []
        var seen = Set<String>()
        let userPreds = userLexicon.predictions(after: anchor, limit: 6)
        for (idx, w) in userPreds.enumerated() where seen.insert(w).inserted {
            out.append(Candidate(
                id: "pred-\(idx)-\(w)",
                text: w,
                reading: "",
                score: 1000 - Double(idx),
                source: .prediction
            ))
        }
        if out.count < 8, let staticPreds = ngram?.predictions(after: anchor, limit: 8) {
            for (idx, w) in staticPreds.enumerated() where out.count < 8 && seen.insert(w).inserted {
                out.append(Candidate(
                    id: "ngpred-\(idx)-\(w)",
                    text: w,
                    reading: "",
                    score: 950 - Double(idx),
                    source: .prediction
                ))
            }
        }
        candidates = out
        onCandidatesChanged?()
    }

    /// Finds the best local prediction anchor from a document tail by checking suffixes
    /// (length 3 → 2 → 1) against user history and the offline ngram.bin v2 index.
    private func resolveLocalAnchor(from context: String) -> String {
        guard !context.isEmpty else { return "" }
        if !userLexicon.predictions(after: context, limit: 1).isEmpty
            || !(ngram?.predictions(after: context, limit: 1).isEmpty ?? true) {
            return context
        }
        for len in stride(from: min(3, context.count), through: 1, by: -1) {
            let suffix = String(context.suffix(len))
            if !userLexicon.predictions(after: suffix, limit: 1).isEmpty {
                return suffix
            }
        }
        for len in stride(from: min(3, context.count), through: 1, by: -1) {
            let suffix = String(context.suffix(len))
            if !(ngram?.predictions(after: suffix, limit: 1).isEmpty ?? true) {
                return suffix
            }
        }
        return lastCommitted.isEmpty ? String(context.suffix(1)) : lastCommitted
    }

    /// Ask for next-word suggestions without polluting `lastCommitted` (which stays the last
    /// single committed word for bigram learning and local predictions).
    /// - Parameters:
    ///   - context: Short document tail for semantic AI prediction (up to 36 chars).
    ///   - lastWord: The exact word just committed, if known. Pass nil when refreshing from
    ///     an existing document tail so suffix lookup picks the best local anchor.
    ///   - hasNetworkAccess: True when keyboard has Full Access (required for cloud LLM).
    func requestNextWordPredictions(context: String, lastWord: String? = nil, hasNetworkAccess: Bool) {
        let trimmed = Self.normalizeContext(context)
        guard !trimmed.isEmpty else {
            predictionStatus = ""
            return
        }
        guard !isComposing else { return }

        // Keep `lastCommitted` as the actual last word — NEVER overwrite it with the full
        // document tail, otherwise bigram learning & local predictions break after every commit.
        let anchor: String
        if let lastWord, !lastWord.isEmpty {
            lastCommitted = lastWord
            anchor = lastWord
        } else {
            anchor = resolveLocalAnchor(from: trimmed)
        }
        lastPredictionContext = trimmed
        applyLocalPredictions(after: anchor)
        scheduleAIPredictions(after: trimmed, hasNetworkAccess: hasNetworkAccess)
    }

    private static func normalizeContext(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return "" }
        // Keep last ~36 chars for richer on-device / cloud AI context.
        if t.count <= 36 { return t }
        return String(t.suffix(36))
    }

    private enum ActiveAIProvider {
        case appleIntelligence
        case cloudLLM
    }

    private func scheduleAIPredictions(after text: String, hasNetworkAccess: Bool = true) {
        llmTask?.cancel()
        let settings = AppSettings.shared
        let mode = settings.aiPredictionMode
        let appleReady = AppleFoundationPredictor.isAvailable
        let cloudConfigured = settings.llmEnabled && settings.hasUsableAPIKey

        let provider: ActiveAIProvider?
        switch mode {
        case .off:
            predictionStatus = ""
            onCandidatesChanged?()
            return
        case .appleIntelligence:
            if appleReady {
                provider = .appleIntelligence
            } else {
                predictionStatus = ""
                onCandidatesChanged?()
                return
            }
        case .auto:
            if appleReady {
                provider = .appleIntelligence
            } else if cloudConfigured && hasNetworkAccess {
                provider = .cloudLLM
            } else {
                predictionStatus = ""
                onCandidatesChanged?()
                return
            }
        case .cloudLLM:
            guard settings.llmEnabled else {
                predictionStatus = ""
                onCandidatesChanged?()
                return
            }
            guard settings.hasUsableAPIKey else {
                predictionStatus = "LLM未設定API Key"
                onCandidatesChanged?()
                return
            }
            guard hasNetworkAccess else {
                predictionStatus = "需開啟「完整取用」才能LLM"
                onCandidatesChanged?()
                return
            }
            provider = .cloudLLM
        }

        guard let activeProvider = provider else { return }
        let local = candidates.filter { $0.source != .llm }
        // Only show loading indicator when the bar has no instant local predictions yet.
        if local.isEmpty {
            predictionStatus = activeProvider == .appleIntelligence ? "AI…" : "LLM…"
            onCandidatesChanged?()
        } else {
            predictionStatus = ""
        }

        let token = text
        llmTask = Task { [weak self] in
            // Debounce rapid consecutive commits to reduce rate-limiting and wasted calls.
            try? await Task.sleep(nanoseconds: 250_000_000)
            guard !Task.isCancelled else { return }

            let words: [String]
            let errorMessage: String?
            switch activeProvider {
            case .appleIntelligence:
                let result = await AppleFoundationPredictor.shared.suggestDetailed(after: token, limit: 5)
                words = result.words
                errorMessage = result.errorMessage
            case .cloudLLM:
                let result = await LLMPredictor.shared.suggestDetailed(after: token, limit: 5)
                words = result.words
                errorMessage = result.errorMessage
            }

            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self else { return }
                // Only apply if still idle and context matches.
                guard !self.isComposing, self.lastPredictionContext == token else { return }
                if words.isEmpty {
                    // Apple AI guardrails / unavailability fail silently so typing stays clean.
                    if activeProvider == .appleIntelligence {
                        self.predictionStatus = ""
                    } else {
                        self.predictionStatus = errorMessage.map { "LLM失敗：\($0)" } ?? "LLM無結果"
                    }
                    self.onCandidatesChanged?()
                    return
                }
                var seen = Set(local.map(\.text))
                var merged = local
                for (i, w) in words.enumerated() where !seen.contains(w) {
                    seen.insert(w)
                    merged.append(Candidate(
                        id: "llm-\(i)-\(w)",
                        text: w,
                        reading: activeProvider == .appleIntelligence ? "AI" : "LLM",
                        score: 900 - Double(i),
                        source: .llm
                    ))
                }
                // Sort by score (local predictions first, then AI/LLM).
                self.candidates = merged.sorted { $0.score > $1.score }
                self.predictionStatus = ""
                self.onCandidatesChanged?()
            }
        }
    }

    func insertPassthroughAndClear(_ text: String) -> String {
        clearComposing()
        predictionStatus = ""
        return text
    }

    func handleSpace() -> String { insertPassthroughAndClear(" ") }
    func handleReturn() -> String { insertPassthroughAndClear("\n") }
    func handleSymbol(_ symbol: String) -> String { insertPassthroughAndClear(symbol) }

    // MARK: - Swift T9 ranking

    private func refreshSwiftCandidates() {
        // Runs on every exit path (including the early-return for empty composing digits) so
        // callers always get the UI to refresh after this call.
        defer { onCandidatesChanged?() }
        // Preedit = text already committed this run (bold head in the bar) + the raw keys still
        // composing after it (e.g. 「你·ㄏㄒㄠㄡ」 after selecting 你 mid-run).
        let committedPrefix = preeditCommitted
        let remainderKeys = composingDigits.isEmpty
            ? ""
            : composingDigits.enumerated()
                .map { i, d in exactTokens[i].map { String($0) } ?? T9KeyMap.keyLabels[d] ?? String(d) }
                .joined(separator: "·")
        preeditDisplay = committedPrefix.isEmpty
            ? remainderKeys
            : (remainderKeys.isEmpty ? committedPrefix : committedPrefix + "·" + remainderKeys)

        guard !composingDigits.isEmpty else {
            if !lastCommitted.isEmpty {
                applyLocalPredictions(after: lastCommitted)
            } else {
                candidates = []
            }
            return
        }

        var items: [T9SortFilter.Item] = []
        let digits = composingDigits
        let inputStream = T9SortFilter.combinedInput(digits: digits, tones: composingTones)
        let prev: String? = lastCommitted.isEmpty ? nil : lastCommitted

        // Score every span hit (~1,200 on a 7-key input) but build Candidates only for those that
        // can still be shown: T9SortFilter keeps just the top 80 partial spans by score, and
        // full-coverage items are listed by score with repeated texts dropped, so nothing past
        // the first `candidateLimit` distinct full texts survives. Same output, far fewer
        // string-building allocations per keystroke.
        var fullHits: [(entry: LexiconEntry, score: Double, boost: Double)] = []
        var partialHits: [(entry: LexiconEntry, coverage: Int, score: Double, boost: Double)] = []
        let allSpans = userLexicon.phrases(forPrefixOf: digits) + hotwords.phrases(forPrefixOf: digits) + lexicon.prefixSpans(of: digits)
        for (span, entries) in allSpans {
            let coverage = span.utf8.count
            for e in entries where !violatesExactTokens(e.reading) {
                // Boost is kept separate from the total score: T9SortFilter uses it to
                // promote learned partial spans past the coverage round-robin.
                let boost = userLexicon.boost(for: e.word, previous: prev)
                let score = PhraseSegmenter.unigramScore(weight: e.weight)
                    + toneScore(tones: e.tones, syllableLengths: e.syllableLengths, t9: e.t9)
                    + boost
                if coverage == digits.utf8.count {
                    fullHits.append((e, score, boost))
                } else {
                    partialHits.append((e, coverage, score, boost))
                }
            }
        }
        fullHits.sort { $0.score > $1.score }
        var fullTexts = Set<String>()
        for hit in fullHits {
            if !fullTexts.contains(hit.entry.word) {
                guard fullTexts.count < candidateLimit else { break }
                fullTexts.insert(hit.entry.word)
            }
            items.append(spanItem(hit.entry, coverage: digits.count, score: hit.score, digits: digits, userBoost: hit.boost))
        }
        partialHits.sort { $0.score > $1.score }
        for hit in partialHits.prefix(80) {
            items.append(spanItem(hit.entry, coverage: hit.coverage, score: hit.score, digits: digits, userBoost: hit.boost))
        }

        if let phrase = PhraseSegmenter.bestPhrase(digits: digits, lexicon: lexicon),
           !violatesExactTokens(phrase.reading) {
            let toneBonus = toneScore(tones: phrase.tones, syllableLengths: phrase.syllableLengths, t9: phrase.t9)
            let userBoost = userLexicon.boost(for: phrase.word, previous: prev)
            items.append(T9SortFilter.Item(
                candidate: Candidate(
                    id: "ph-\(phrase.word)-\(phrase.reading)",
                    text: phrase.word,
                    reading: phrase.reading,
                    score: PhraseSegmenter.unigramScore(weight: phrase.weight) + 200 + toneBonus + userBoost,
                    source: .exact,
                    coverage: digits.count
                ),
                coverage: digits.count,
                fullCoverage: true,
                orphanTone: false,
                userBoost: userBoost
            ))
        }

        // Log-probability + tone-aware + N-gram beam search: every segment pays `-logNorm`
        // inside `logWeightSum`, naturally preferring real phrases over chops while still
        // letting high-frequency multi-word sentences beat low-frequency junk phrases.
        let paths = PhraseSegmenter.nBest(
            digits: digits,
            lexicon: lexicon,
            limit: 8,
            initialPrev: prev,
            hasToneInSpan: { [toneMarks] start, end in
                toneMarks.contains { $0.digits > start && $0.digits <= end }
            },
            extraEntries: { [userLexicon, hotwords] span in userLexicon.phrases(exact: span) + hotwords.phrases(exact: span) },
            transitionBonus: { [ngram, userLexicon] prev2, prev1, curr in
                (ngram?.score(prev2: prev2, prev1: prev1, word: curr) ?? 0)
                    + userLexicon.bigramBoost(previous: prev1, word: curr)
            },
            bonus: { e, start in
                toneScore(tones: e.tones, syllableLengths: e.syllableLengths, t9: e.t9, offset: start)
            }
        )
        for (pi, path) in paths.enumerated() {
            let pathBoost = userLexicon.boost(for: path.text, previous: prev)
            let pathItem = T9SortFilter.Item(
                candidate: Candidate(
                    id: "seg-\(pi)-\(path.text)",
                    text: path.text,
                    reading: path.reading,
                    score: path.totalScore + pathBoost,
                    source: .exact,
                    coverage: digits.count
                ),
                coverage: digits.count,
                fullCoverage: true,
                orphanTone: false,
                userBoost: pathBoost + path.transitionBonus
            )
            if !violatesExactTokens(path.reading) { items.append(pathItem) }
            if path.count > 1, let first = path.entries.first, !violatesExactTokens(first.reading) {
                let firstBoost = userLexicon.boost(for: first.word, previous: prev)
                items.append(T9SortFilter.Item(
                    candidate: Candidate(
                        id: "seg1-\(pi)-\(first.word)",
                        text: first.word,
                        reading: first.reading,
                        score: PhraseSegmenter.unigramScore(weight: first.weight)
                            + toneScore(tones: first.tones, syllableLengths: first.syllableLengths, t9: first.t9)
                            + firstBoost,
                        source: .exact,
                        coverage: first.t9.count
                    ),
                    coverage: first.t9.count,
                    fullCoverage: false,
                    orphanTone: false,
                    userBoost: firstBoost
                ))
            }
        }

        if AppSettings.shared.fuzzyNeighborEnabled {
            for m in FuzzyMatcher.fuzzy(digits: digits, lexicon: lexicon, maxDistance: 1, limit: 12)
            where !violatesExactTokens(m.entry.reading) {
                let toneBonus = toneScore(tones: m.entry.tones, syllableLengths: m.entry.syllableLengths, t9: m.entry.t9) * 0.5
                let userBoost = userLexicon.boost(for: m.entry.word, previous: prev)
                items.append(T9SortFilter.Item(
                    candidate: Candidate(
                        id: "fz-\(m.entry.word)-\(m.entry.reading)",
                        text: m.entry.word,
                        reading: m.entry.reading,
                        score: PhraseSegmenter.unigramScore(weight: m.entry.weight) + toneBonus + userBoost - Double(m.distance) * 3_500,
                        source: m.kind,
                        coverage: m.entry.t9.count
                    ),
                    coverage: m.entry.t9.count,
                    fullCoverage: m.entry.t9.count == digits.count && m.distance == 0,
                    orphanTone: false,
                    userBoost: userBoost
                ))
            }
        }

        items.sort { $0.candidate.score > $1.candidate.score }
        let firstToneBoundary = toneMarks.first(where: { $0.digits > 0 && $0.digits < digits.count })?.digits
        let sorted = T9SortFilter.sort(
            items: items,
            inputDigitsAndTones: inputStream,
            digitsCount: digits.count,
            firstToneBoundary: firstToneBoundary
        )
        candidates = Array(sorted.prefix(candidateLimit))
    }

    private func spanItem(_ e: LexiconEntry, coverage: Int, score: Double, digits: String, userBoost: Double) -> T9SortFilter.Item {
        T9SortFilter.Item(
            candidate: Candidate(
                id: "span-\(digits.prefix(coverage))-\(e.word)-\(e.reading)",
                text: e.word,
                reading: e.reading,
                score: score,
                source: .exact,
                coverage: coverage
            ),
            coverage: coverage,
            fullCoverage: coverage == digits.count,
            orphanTone: false,
            userBoost: userBoost
        )
    }

    /// True if `reading` has a different zhuyin symbol than the one long-pressed at that position.
    private func violatesExactTokens(_ reading: String) -> Bool {
        guard !exactTokens.isEmpty else { return false }
        // One symbol per T9 digit — the same filter SyllableCodec uses to build `t9`.
        let symbols = Array(reading.filter { T9KeyMap.tokenToKey[$0] != nil })
        return exactTokens.contains { $0.key < symbols.count && symbols[$0.key] != $0.value }
    }

    /// Matches each typed tone to the syllable it was pressed for, by comparing the digit
    /// count at press time against this candidate's own per-syllable digit boundaries —
    /// NOT by press order. Two syllables can need different tones typed in either order
    /// (e.g. tone pressed right after the first syllable, more digits typed after that for
    /// a second, untoned syllable); assuming the last-pressed tone belongs to the last
    /// syllable silently misattributes it whenever the counts don't line up.
    ///
    /// `offset`: score one segment of a phrase that starts at this digit; tone presses outside
    /// the segment are ignored instead of penalized.
    private func toneScore(tones entryTones: String, syllableLengths: String, t9: String, offset: Int? = nil) -> Double {
        guard !toneMarks.isEmpty else { return 0 }
        let lengths = syllableLengths.utf8  // one ASCII digit per syllable
        guard entryTones.count == lengths.count else { return 0 }
        // Runs for every hit on every keystroke once a tone is typed: minimal allocations.
        let start = offset ?? 0
        var end = start
        for len in lengths { end += Int(len) - 48 }  // ASCII '0'
        let t9Bytes = Array(t9.utf8)

        var bonus: Double = 0
        for mark in toneMarks {
            guard mark.digits > 0 else { continue }
            if offset != nil, mark.digits <= start || mark.digits > end { continue }
            // Tone and T9 slice of the syllable that ends exactly where the tone key was pressed.
            var boundary = start
            var relStart = 0
            var matched: Character?
            var matchedRelEnd = 0
            for (len, tone) in zip(lengths, entryTones) {
                let sylLen = Int(len) - 48
                boundary += sylLen
                let relEnd = relStart + sylLen
                if boundary >= mark.digits {
                    if boundary == mark.digits {
                        matched = tone
                        matchedRelEnd = relEnd
                    }
                    break
                }
                relStart = relEnd
            }
            guard let entryTone = matched else {
                bonus -= 3_000 // this candidate doesn't have a syllable break where the tone was pressed
                continue
            }
            guard entryTone != "-" else { continue } // unknown tone: no anchor either way
            if mark.tone == entryTone {
                bonus += 4_000
            } else {
                // Zero-allocation check for "19" (不) and "6" (一) without slicing String.
                let sliceLen = matchedRelEnd - relStart
                let isBu = sliceLen == 2 && relStart + 1 < t9Bytes.count
                    && t9Bytes[relStart] == 49 && t9Bytes[relStart + 1] == 57 // '1', '9'
                let isYi = sliceLen == 1 && relStart < t9Bytes.count && t9Bytes[relStart] == 54 // '6'
                let isSoft: Bool
                if (mark.tone == "˙" && entryTone == "q") || (mark.tone == "q" && entryTone == "˙") {
                    isSoft = true
                } else if isBu, (mark.tone == "y" && entryTone == "w") || (mark.tone == "w" && entryTone == "y") {
                    isSoft = true
                } else if isYi,
                          (mark.tone == "q" || mark.tone == "w" || mark.tone == "y"),
                          (entryTone == "q" || entryTone == "w" || entryTone == "y") {
                    isSoft = true
                } else {
                    isSoft = false
                }
                bonus += isSoft ? 1_500 : -9_000
            }
        }
        return bonus
    }
}
