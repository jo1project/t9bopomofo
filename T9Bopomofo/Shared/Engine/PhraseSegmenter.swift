import Foundation

/// Beam-search N-best segmentation over T9 digits using log-probability scoring.
enum PhraseSegmenter {
    /// Log-probability normalization constant (~1000 * ln(N) tuned to corpus scale).
    /// Every segment pays `-logNorm`, naturally favoring real multi-char phrases over chops
    /// while still letting high-frequency multi-word sequences beat low-frequency junk phrases.
    static let logNorm: Double = 16_500.0

    /// Unified log-frequency unigram score for a single lexicon entry.
    static func unigramScore(weight: Int) -> Double {
        1_000.0 * log(Double(max(weight, 0)) + 1.0) - logNorm
    }

    /// One segment plus the path it extends. Appending used to copy the whole entries array:
    /// 6k-14k paths per keystroke, each copying and retaining every entry's strings.
    final class Node: Sendable {
        let entry: LexiconEntry
        let parent: Node?
        init(_ entry: LexiconEntry, parent: Node?) {
            self.entry = entry
            self.parent = parent
        }
    }

    struct Path {
        let last: Node?
        /// Segment count.
        let count: Int
        /// Sum of `unigramScore(weight:)` across all segments in the path.
        let logWeightSum: Double
        /// Sum of the caller's per-entry bonus (tone match), so the beam can rank by it.
        let bonus: Double
        /// Sum of 2-gram / 3-gram and user transition bonuses between adjacent segments.
        let transitionBonus: Double
        /// Total Viterbi/beam score combining unigram log-probs, tone bonuses, and transitions.
        var totalScore: Double { logWeightSum + bonus + transitionBonus }

        /// Built on demand; only the handful of returned paths need it.
        var entries: [LexiconEntry] {
            var out: [LexiconEntry] = []
            out.reserveCapacity(count)
            var n = last
            while let node = n {
                out.append(node.entry)
                n = node.parent
            }
            return out.reversed()
        }
        var text: String { entries.map(\.word).joined() }
        var reading: String { entries.map(\.reading).joined(separator: " ") }
        var tones: String { entries.map(\.tones).joined() }
        var syllableLengths: String { entries.map(\.syllableLengths).joined() }

        static let empty = Path(last: nil, count: 0, logWeightSum: 0, bonus: 0, transitionBonus: 0)

        private init(last: Node?, count: Int, logWeightSum: Double, bonus: Double, transitionBonus: Double) {
            self.last = last
            self.count = count
            self.logWeightSum = logWeightSum
            self.bonus = bonus
            self.transitionBonus = transitionBonus
        }

        func appending(_ e: LexiconEntry, bonus b: Double, transitionBonus tb: Double = 0) -> Path {
            Path(
                last: Node(e, parent: last),
                count: count + 1,
                logWeightSum: logWeightSum + PhraseSegmenter.unigramScore(weight: e.weight),
                bonus: bonus + b,
                transitionBonus: transitionBonus + tb
            )
        }

        /// Higher total log-probability score wins; fewer segments breaks exact ties.
        static func better(_ a: Path, _ b: Path) -> Bool {
            if a.totalScore != b.totalScore { return a.totalScore > b.totalScore }
            return a.count < b.count
        }
    }

    static func bestPhrase(digits: String, lexicon: DictionaryLoader) -> LexiconEntry? {
        lexicon.exact(digits: digits).first
    }

    /// Beam search for N-best segmentations (e.g. 不是+不行 vs 不是+不幸).
    /// - Parameter hasToneInSpan: returns true when any typed tone mark falls inside `(start, end]`,
    ///   disabling pre-tone-scoring bucket truncation so low-frequency toned chars (e.g. 吃) survive.
    /// - Parameter bonus: extra score for an entry starting at a digit offset (tone match).
    /// - Parameter transitionBonus: 2-gram / 3-gram transition score given `(prev2, prev1, curr)`.
    static func nBest(
        digits: String,
        lexicon: DictionaryLoader,
        limit: Int = 6,
        maxWordKeys: Int = 12,
        beam: Int = 32,
        initialPrev: String? = nil,
        hasToneInSpan: (Int, Int) -> Bool = { _, _ in false },
        extraEntries: (String) -> [LexiconEntry] = { _ in [] },
        transitionBonus: (String?, String?, String) -> Double = { _, _, _ in 0 },
        bonus: (LexiconEntry, Int) -> Double = { _, _ in 0 }
    ) -> [Path] {
        guard !digits.isEmpty else { return [] }
        let chars = Array(digits)

        // dp[i] = paths covering digits[0..<i]
        var dp: [[Path]] = Array(repeating: [], count: chars.count + 1)
        dp[0] = [Path.empty]

        for i in 0..<chars.count {
            guard !dp[i].isEmpty else { continue }
            if dp[i].count > beam {
                dp[i] = Array(dp[i].sorted(by: Path.better).prefix(beam))
            }
            // Same T9 key covers several zhuyin symbols (e.g. ㄔㄘㄣㄧ on key 6), so a short
            // span has hundreds of homophones. Skip pre-truncation whenever a typed tone mark
            // lands in the span, so the right-tone homophone survives before cutting to top 16.
            var hits: [(entry: LexiconEntry, bonus: Double)] = []
            for len in 1...min(maxWordKeys, chars.count - i) {
                let span = String(chars[i..<(i + len)])
                let lookupLimit = hasToneInSpan(i, i + len) ? Int.max : 64
                let combined = extraEntries(span) + lexicon.exact(digits: span, limit: lookupLimit)
                guard !combined.isEmpty else { continue }
                let scored = combined.map { entry -> (entry: LexiconEntry, bonus: Double, total: Double) in
                    let b = bonus(entry, i)
                    return (entry, b, unigramScore(weight: entry.weight) + b)
                }
                hits += scored
                    .sorted { $0.total > $1.total }
                    .prefix(16)
                    .map { (entry: $0.entry, bonus: $0.bonus) }
            }
            for prev in dp[i] {
                let prev1 = prev.last?.entry.word ?? initialPrev
                let prev2 = prev.last != nil ? (prev.last?.parent?.entry.word ?? initialPrev) : nil
                for hit in hits {
                    let tb = transitionBonus(prev2, prev1, hit.entry.word)
                    dp[i + hit.entry.t9.utf8.count].append(
                        prev.appending(hit.entry, bonus: hit.bonus, transitionBonus: tb)
                    )
                }
            }
        }

        // Dedup by surface text
        var seen = Set<String>()
        var out: [Path] = []
        for p in dp[chars.count].sorted(by: Path.better) {
            if seen.insert(p.text).inserted {
                out.append(p)
            }
            if out.count >= limit { break }
        }
        return out
    }
}
