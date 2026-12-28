import Foundation

/// Port of Hamster / rime-bopomofo-t9 `rime.lua` `t9_sort_filter` (v16).
///
/// Ranking goals (same as upstream, plus learned candidates):
/// 1. Full-coverage candidates first (whole phrase / sentence)
/// 2. Learned partial spans (user-lexicon boosted) right after them, score-ordered
/// 3. If a tone anchors the first syllable, promote that syllable's best char
/// 4. Round-robin partial spans by coverage length (long→short each round)
/// 5. Orphan-tone breaks last (断在声调键前的无效断词)
enum T9SortFilter {
    struct Item {
        var candidate: Candidate
        /// How many composing digits this candidate consumes.
        var coverage: Int
        /// True if coverage equals the full input length.
        var fullCoverage: Bool
        /// True if the next input char after this span is a tone key (invalid break).
        var orphanTone: Bool
        /// UserLexicon boost (freq + bigram, sqrt-scaled) already inside `candidate.score`.
        /// > 0 marks a learned candidate: a partial span the user picked before leaves the
        /// coverage buckets and is emitted right after the full-coverage group — score can
        /// only reorder WITHIN a bucket, so without this a boosted short span stays locked
        /// behind every longer span no matter how often it was picked.
        var userBoost: Double = 0
    }

    private static let toneKeys: Set<Character> = ["q", "w", "x", "y"]

    /// - Parameters:
    ///   - inputDigitsAndTones: digits + tones concatenated (see `combinedInput`), used only for
    ///     the orphan-tone lookahead below.
    ///   - digitsCount: T9 digit count alone. `item.coverage` is always in digit-only units (every
    ///     caller sets it that way), so full-coverage MUST compare against this, not against
    ///     `inputDigitsAndTones.count` — comparing against the combined length meant a candidate
    ///     stopped being "full" the moment any tone key was pressed (coverage no longer >= the
    ///     now-longer combined length), while FuzzyMatcher's one-digit-longer "missing key" guesses
    ///     coincidentally became "full" instead and jumped to the front.
    static func sort(
        items: [Item],
        inputDigitsAndTones: String,
        digitsCount: Int,
        firstToneBoundary: Int? = nil
    ) -> [Candidate] {
        guard !items.isEmpty else { return [] }
        let input = Array(inputDigitsAndTones)

        var full: [Item] = []
        var learned: [Item] = []
        var buckets: [Int: [Item]] = [:]
        var orphans: [Item] = []
        var maxCov = 0

        var partials = 0
        for var item in items {
            let cov = item.coverage
            item.fullCoverage = cov == digitsCount
            // A partial span the user picked before jumps the round-robin entirely: they
            // are retyping this input because of that word, so history outranks the
            // structural coverage order (and its orphan-tone status — explicit past
            // picks beat the invalid-break heuristic).
            if !item.fullCoverage, item.userBoost > 0 {
                learned.append(item)
                continue
            }
            // Only the top 80 partial spans are ranked; full-coverage items are never cut. They
            // used to be: on long input a segmented phrase (想一下) scores below common single
            // chars, fell outside the top 80, and only partial spans (想要, 享有) were shown.
            if !item.fullCoverage {
                partials += 1
                if partials > 80 { continue }
            }
            if !item.fullCoverage, cov < input.count {
                let next = input[cov]
                item.orphanTone = toneKeys.contains(next)
            }
            if item.fullCoverage {
                full.append(item)
            } else if item.orphanTone {
                orphans.append(item)
            } else {
                buckets[cov, default: []].append(item)
                maxCov = max(maxCov, cov)
            }
        }

        // First-syllable promote: prefer explicit tone boundary from InputEngine when available,
        // falling back to scanning `input` for legacy callers that interleave tones inline.
        var promoted: Item?
        let promoteCov: Int? = {
            if let firstToneBoundary, firstToneBoundary > 0, firstToneBoundary < digitsCount {
                return firstToneBoundary
            }
            if let toneIdx = input.firstIndex(where: { toneKeys.contains($0) }) {
                return input.distance(from: input.startIndex, to: toneIdx)
            }
            return nil
        }()
        if let cov = promoteCov, var b = buckets[cov], !b.isEmpty {
            promoted = b.removeFirst()
            buckets[cov] = b
        }

        var ordered: [Candidate] = []
        ordered.append(contentsOf: full.map(\.candidate))
        // Learned partial spans, best first. Capped and text-deduped so a heavy history
        // can't fill the whole bar and crowd out fresh (never-picked) candidates.
        var learnedSeen = Set<String>()
        var learnedEmitted = 0
        for item in learned.sorted(by: { $0.candidate.score > $1.candidate.score }) {
            guard learnedEmitted < 6 else { break }
            if learnedSeen.insert(item.candidate.text).inserted {
                ordered.append(item.candidate)
                learnedEmitted += 1
            }
        }
        if let promoted {
            ordered.append(promoted.candidate)
        }

        var round = 0
        var emitted = true
        while emitted {
            emitted = false
            for cov in stride(from: maxCov, through: 1, by: -1) {
                guard let b = buckets[cov], round < b.count else { continue }
                ordered.append(b[round].candidate)
                emitted = true
            }
            round += 1
            if round > 40 { break }
        }

        ordered.append(contentsOf: orphans.map(\.candidate))

        // Dedup by text keeping first (higher priority) occurrence
        var seen = Set<String>()
        var out: [Candidate] = []
        for c in ordered {
            if seen.insert(c.text).inserted {
                out.append(c)
            }
        }
        return out
    }

    /// Find first tone position treating composingDigits + composingTones as Rime input stream.
    /// Our engine stores tones separately; approximate by appending tones at end for orphan checks,
    /// and using digit coverage for spans.
    static func combinedInput(digits: String, tones: String) -> String {
        // Rime streams tones inline after each syllable; we only know trailing tones.
        // For orphan detection on partial spans, append typed tones at the end.
        digits + tones
    }
}
