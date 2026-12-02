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

    private func applyLocalPredictions(after text: String) {
        let preds = userLexicon.predictions(after: text)
        candidates = preds.enumerated().map { idx, w in
            Candidate(id: "pred-\(idx)-\(w)", text: w, reading: "", score: 1000 - Double(idx), source: .prediction)
        }
        onCandidatesChanged?()
    }

    /// Ask for next-word suggestions. `context` should be the latest committed text
    /// (or a short document tail). Requires Full Access for network.
    func requestNextWordPredictions(context: String, hasNetworkAccess: Bool) {
        let trimmed = Self.normalizeContext(context)
        guard !trimmed.isEmpty else {
            predictionStatus = ""
            return
        }
        guard !isComposing else { return }

        lastCommitted = trimmed
        lastPredictionContext = trimmed
        applyLocalPredictions(after: trimmed)
        scheduleLLMPredictions(after: trimmed, hasNetworkAccess: hasNetworkAccess)
    }

    private static func normalizeContext(_ raw: String) -> String {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !t.isEmpty else { return "" }
        // Prefer last ~24 chars / last short clause for LLM context.
        if t.count <= 24 { return t }
        return String(t.suffix(24))
    }

    private func scheduleLLMPredictions(after text: String, hasNetworkAccess: Bool = true) {
        llmTask?.cancel()
        // No reloadFromDisk() here: it hit the Keychain 2-3x on the main thread on every commit.
        // The getters already re-read the settings file when its mtime moves.
        guard AppSettings.shared.llmEnabled else {
            predictionStatus = ""
            onCandidatesChanged?()
            return
        }
        guard AppSettings.shared.hasUsableAPIKey else {
            predictionStatus = "LLM未設定API Key"
            onCandidatesChanged?()
            return
        }
        guard hasNetworkAccess else {
            predictionStatus = "需開啟「完整取用」才能LLM"
            onCandidatesChanged?()
            return
        }

        predictionStatus = "LLM…"
        onCandidatesChanged?()
        let local = candidates.filter { $0.source != .llm }
        let token = text
        llmTask = Task { [weak self] in
            let result = await LLMPredictor.shared.suggestDetailed(after: token, limit: 5)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                guard let self else { return }
                // Only apply if still idle and context matches.
                guard !self.isComposing, self.lastPredictionContext == token else { return }
                if result.words.isEmpty {
                    self.predictionStatus = result.errorMessage.map { "LLM失敗：\($0)" } ?? "LLM無結果"
                    self.onCandidatesChanged?()
                    return
                }
                var seen = Set(local.map(\.text))
                var merged = local
                for (i, w) in result.words.enumerated() where !seen.contains(w) {
                    seen.insert(w)
                    merged.append(Candidate(
                        id: "llm-\(i)-\(w)",
                        text: w,
                        reading: "LLM",
                        score: 900 - Double(i),
                        source: .llm
                    ))
                }
                // ponytail: sort by score (local predictions first, then LLM)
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
                let preds = userLexicon.predictions(after: lastCommitted)
                candidates = preds.enumerated().map { idx, w in
                    Candidate(id: "pred-\(idx)-\(w)", text: w, reading: "", score: 1000 - Double(idx), source: .prediction)
                }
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
        let allSpans = userLexicon.phrases(forPrefixOf: digits) + lexicon.prefixSpans(of: digits)
        for (span, entries) in allSpans {
            let coverage = span.utf8.count
            for e in entries where !violatesExactTokens(e.reading) {
                // Boost is kept separate from the total score: T9SortFilter uses it to
                // promote learned partial spans past the coverage round-robin.
                let boost = userLexicon.boost(for: e.word, previous: prev)
                let score = Double(e.weight)
                    + toneScore(tones: e.tones, syllableLengths: e.syllableLengths)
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
            let toneBonus = toneScore(tones: phrase.tones, syllableLengths: phrase.syllableLengths)
            let userBoost = userLexicon.boost(for: phrase.word, previous: prev)
            items.append(T9SortFilter.Item(
                candidate: Candidate(
                    id: "ph-\(phrase.word)-\(phrase.reading)",
                    text: phrase.word,
                    reading: phrase.reading,
                    score: Double(phrase.weight) + 500 + toneBonus + userBoost,
                    source: .exact,
                    coverage: digits.count
                ),
                coverage: digits.count,
                fullCoverage: true,
                orphanTone: false,
                userBoost: userBoost
            ))
        }

        // Tone-aware + N-gram beam: combines static 2-gram/3-gram transitions and user bigrams
        // so natural collocations survive beam pruning and rank above random homophone chops.
        let paths = PhraseSegmenter.nBest(
            digits: digits,
            lexicon: lexicon,
            limit: 8,
            initialPrev: prev,
            extraEntries: { span in userLexicon.phrases(exact: span) },
            transitionBonus: { [ngram, userLexicon] prev2, prev1, curr in
                (ngram?.score(prev2: prev2, prev1: prev1, word: curr) ?? 0)
                    + userLexicon.bigramBoost(previous: prev1, word: curr)
            },
            bonus: { e, start in
                toneScore(tones: e.tones, syllableLengths: e.syllableLengths, offset: start)
            }
        )
        for (pi, path) in paths.enumerated() {
            let toneBonus = toneScore(tones: path.tones, syllableLengths: path.syllableLengths)
            // Proportional (not flat) penalty: libchewing single-char weights can be ~10x a real
            // phrase's weight, so a flat penalty is swamped and a chop of two common chars
            // (e.g. 但+試) out-ranks the real phrase (但是). Scale the penalty to the path's own
            // weight so it stays meaningful regardless of the corpus's weight range.
            // ponytail: 0.75 is a tuned constant, not a language model — revisit if mis-ranks show up.
            let segCount = Double(max(0, path.count - 1))
            let segPenalty = Double(path.weight) * segCount * 0.75
            let pathBoost = userLexicon.boost(for: path.text, previous: prev)
            let pathItem = T9SortFilter.Item(
                candidate: Candidate(
                    id: "seg-\(pi)-\(path.text)",
                    text: path.text,
                    reading: path.reading,
                    score: Double(path.weight) + toneBonus + path.transitionBonus + pathBoost - segPenalty,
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
                        score: Double(first.weight) + toneScore(tones: first.tones, syllableLengths: first.syllableLengths) + firstBoost,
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
                let toneBonus = toneScore(tones: m.entry.tones, syllableLengths: m.entry.syllableLengths) * 0.5
                let userBoost = userLexicon.boost(for: m.entry.word, previous: prev)
                items.append(T9SortFilter.Item(
                    candidate: Candidate(
                        id: "fz-\(m.entry.word)-\(m.entry.reading)",
                        text: m.entry.word,
                        reading: m.entry.reading,
                        score: Double(m.entry.weight) * 0.45 + toneBonus + userBoost - Double(m.distance) * 300,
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
        let sorted = T9SortFilter.sort(items: items, inputDigitsAndTones: inputStream, digitsCount: digits.count)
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
    private func toneScore(tones entryTones: String, syllableLengths: String, offset: Int? = nil) -> Double {
        guard !toneMarks.isEmpty else { return 0 }
        let lengths = syllableLengths.utf8  // one ASCII digit per syllable
        guard entryTones.count == lengths.count else { return 0 }
        // Runs for every hit on every keystroke once a tone is typed: no arrays or dictionaries.
        let start = offset ?? 0
        var end = start
        for len in lengths { end += Int(len) - 48 }  // ASCII '0'

        var bonus: Double = 0
        for mark in toneMarks {
            if offset != nil, mark.digits <= start || mark.digits > end { continue }
            // Tone of the syllable that ends exactly where the tone key was pressed.
            var boundary = start
            var matched: Character?
            for (len, tone) in zip(lengths, entryTones) {
                boundary += Int(len) - 48
                if boundary >= mark.digits {
                    if boundary == mark.digits { matched = tone }
                    break
                }
            }
            guard let entryTone = matched else {
                bonus -= 500 // this candidate doesn't have a syllable break where the tone was pressed
                continue
            }
            guard entryTone != "-" else { continue } // neutral/unknown tone: no anchor either way
            bonus += (mark.tone == entryTone) ? 12_000 : -18_000
        }
        return bonus
    }
}
