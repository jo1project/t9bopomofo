import Foundation

/// Memory-mapped compressed 2-gram / 3-gram language model + offline next-word predictions (`ngram.bin`).
///
/// Format v1 ("T9NG", little-endian):
///   header      16 bytes: magic "T9NG" (UInt32), version 1 (UInt32), bigramCount (UInt32), trigramCount (UInt32)
///   bigrams     bigramCount  × 12 bytes: (fnv1a64("w1\x1fw2"), score Int32), sorted ascending by hash
///   trigrams    trigramCount × 12 bytes: (fnv1a64("w1\x1fw2\x1fw3"), score Int32), sorted ascending by hash
///
/// Format v2 ("T9NG", little-endian):
///   header      20 bytes: magic "T9NG" (UInt32), version 2 (UInt32), bigramCount (UInt32),
///                         trigramCount (UInt32), predKeyCount (UInt32)
///   bigrams     bigramCount  × 12 bytes: (fnv1a64("w1\x1fw2"), score Int32), sorted ascending by hash
///   trigrams    trigramCount × 12 bytes: (fnv1a64("w1\x1fw2\x1fw3"), score Int32), sorted ascending by hash
///   predKeys    predKeyCount × 16 bytes: (fnv1a64(prevWord), firstValIdx UInt32, valCount UInt32), sorted by hash
///   predValues  totalVals    × 8 bytes:  (strOff UInt32, strLen UInt32), ordered best-first per key
///   strings     UTF-8 blob; strOff is relative to its start
///
/// Zero heap allocation per transition lookup and clean file-backed pages (0 MB dirty RAM).
struct MappedNGram: Sendable {
    static let magic: UInt32 = 0x474E_3954 // "T9NG"
    private static let recordSize = 12
    private static let predKeySize = 16
    private static let predValSize = 8

    private static let fnvOffset: UInt64 = 14_695_981_039_346_656_037
    private static let fnvPrime: UInt64 = 1_099_511_628_211

    private let data: Data
    let version: UInt32
    let bigramCount: Int
    let trigramCount: Int
    let predKeyCount: Int
    private let bigramsStart: Int
    private let trigramsStart: Int
    private let predKeysStart: Int
    private let predValuesStart: Int
    private let stringsStart: Int

    init?(url: URL) {
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped),
              data.count >= 16 else { return nil }
        let (magic, ver, bi, tri) = data.withUnsafeBytes { p in
            (Self.u32(p, 0), Self.u32(p, 4), Int(Self.u32(p, 8)), Int(Self.u32(p, 12)))
        }
        guard magic == Self.magic else { return nil }

        if ver == 1 {
            let biStart = 16
            let triStart = biStart + bi * Self.recordSize
            let totalSize = triStart + tri * Self.recordSize
            guard totalSize <= data.count else { return nil }
            self.data = data
            self.version = ver
            self.bigramCount = bi
            self.trigramCount = tri
            self.predKeyCount = 0
            self.bigramsStart = biStart
            self.trigramsStart = triStart
            self.predKeysStart = totalSize
            self.predValuesStart = totalSize
            self.stringsStart = totalSize
        } else if ver == 2 {
            guard data.count >= 20 else { return nil }
            let predKeys = Int(data.withUnsafeBytes { Self.u32($0, 16) })
            let biStart = 20
            let triStart = biStart + bi * Self.recordSize
            let pKeysStart = triStart + tri * Self.recordSize
            let pValsStart = pKeysStart + predKeys * Self.predKeySize
            guard pValsStart <= data.count else { return nil }

            // Derive stringsStart safely from the last predKey entry (max firstValIdx + valCount).
            var totalVals = 0
            if predKeys > 0 {
                totalVals = data.withUnsafeBytes { p in
                    var maxEnd = 0
                    for i in 0..<predKeys {
                        let off = pKeysStart + i * Self.predKeySize
                        let end = Int(Self.u32(p, off + 8)) + Int(Self.u32(p, off + 12))
                        if end > maxEnd { maxEnd = end }
                    }
                    return maxEnd
                }
            }
            let strStart = pValsStart + totalVals * Self.predValSize
            guard strStart <= data.count else { return nil }

            self.data = data
            self.version = ver
            self.bigramCount = bi
            self.trigramCount = tri
            self.predKeyCount = predKeys
            self.bigramsStart = biStart
            self.trigramsStart = triStart
            self.predKeysStart = pKeysStart
            self.predValuesStart = pValsStart
            self.stringsStart = strStart
        } else {
            return nil
        }
    }

    static func loadFromBundle(bundle: Bundle = .main) -> MappedNGram? {
        for sub in ["chewing", nil] as [String?] {
            if let url = bundle.url(forResource: "ngram", withExtension: "bin", subdirectory: sub),
               let model = MappedNGram(url: url) {
                return model
            }
        }
        return nil
    }

    func score(prev2: String?, prev1: String?, word: String) -> Double {
        if let prev2, !prev2.isEmpty, let prev1, !prev1.isEmpty, trigramCount > 0,
           let s = lookupScore(hash: Self.hash3(prev2, prev1, word), start: trigramsStart, count: trigramCount) {
            return Double(s)
        }
        if let prev1, !prev1.isEmpty, bigramCount > 0,
           let s = lookupScore(hash: Self.hash2(prev1, word), start: bigramsStart, count: bigramCount) {
            return Double(s)
        }
        return 0
    }

    func bigramScore(_ w1: String, _ w2: String) -> Int32? {
        guard bigramCount > 0 else { return nil }
        return lookupScore(hash: Self.hash2(w1, w2), start: bigramsStart, count: bigramCount)
    }

    func trigramScore(_ w1: String, _ w2: String, _ w3: String) -> Int32? {
        guard trigramCount > 0 else { return nil }
        return lookupScore(hash: Self.hash3(w1, w2, w3), start: trigramsStart, count: trigramCount)
    }

    /// Offline next-word predictions following `word` (T9NG v2 only).
    func predictions(after word: String, limit: Int = 6) -> [String] {
        guard predKeyCount > 0, !word.isEmpty, limit > 0 else { return [] }
        let target = Self.hash1(word)
        return data.withUnsafeBytes { p in
            var lo = 0
            var hi = predKeyCount
            while lo < hi {
                let mid = (lo + hi) >> 1
                let off = predKeysStart + mid * Self.predKeySize
                let h = Self.u64(p, off)
                if h == target {
                    let first = Int(Self.u32(p, off + 8))
                    let count = min(Int(Self.u32(p, off + 12)), limit)
                    var out: [String] = []
                    out.reserveCapacity(count)
                    for i in first..<(first + count) {
                        let vOff = predValuesStart + i * Self.predValSize
                        let sOff = Int(Self.u32(p, vOff))
                        let sLen = Int(Self.u32(p, vOff + 4))
                        let start = stringsStart + sOff
                        let end = start + sLen
                        guard end <= p.count else { continue }
                        let slice = UnsafeRawBufferPointer(rebasing: p[start..<end])
                        out.append(String(decoding: slice, as: UTF8.self))
                    }
                    return out
                }
                if h < target {
                    lo = mid + 1
                } else {
                    hi = mid
                }
            }
            return []
        }
    }

    private func lookupScore(hash target: UInt64, start: Int, count: Int) -> Int32? {
        data.withUnsafeBytes { p in
            var lo = 0
            var hi = count
            while lo < hi {
                let mid = (lo + hi) >> 1
                let off = start + mid * Self.recordSize
                let h = Self.u64(p, off)
                if h == target {
                    return Int32(bitPattern: Self.u32(p, off + 8))
                }
                if h < target {
                    lo = mid + 1
                } else {
                    hi = mid
                }
            }
            return nil
        }
    }

    @inline(__always)
    static func hash1(_ w: String) -> UInt64 {
        var h = fnvOffset
        for b in w.utf8 { h ^= UInt64(b); h &*= fnvPrime }
        return h
    }

    @inline(__always)
    static func hash2(_ w1: String, _ w2: String) -> UInt64 {
        var h = fnvOffset
        for b in w1.utf8 { h ^= UInt64(b); h &*= fnvPrime }
        h ^= 0x1f; h &*= fnvPrime
        for b in w2.utf8 { h ^= UInt64(b); h &*= fnvPrime }
        return h
    }

    @inline(__always)
    static func hash3(_ w1: String, _ w2: String, _ w3: String) -> UInt64 {
        var h = fnvOffset
        for b in w1.utf8 { h ^= UInt64(b); h &*= fnvPrime }
        h ^= 0x1f; h &*= fnvPrime
        for b in w2.utf8 { h ^= UInt64(b); h &*= fnvPrime }
        h ^= 0x1f; h &*= fnvPrime
        for b in w3.utf8 { h ^= UInt64(b); h &*= fnvPrime }
        return h
    }

    @inline(__always)
    private static func u32(_ p: UnsafeRawBufferPointer, _ off: Int) -> UInt32 {
        UInt32(littleEndian: p.loadUnaligned(fromByteOffset: off, as: UInt32.self))
    }

    @inline(__always)
    private static func u64(_ p: UnsafeRawBufferPointer, _ off: Int) -> UInt64 {
        UInt64(littleEndian: p.loadUnaligned(fromByteOffset: off, as: UInt64.self))
    }

    static func encode(bigrams: [(UInt64, Int32)], trigrams: [(UInt64, Int32)]) -> Data {
        let sortedBi = deduplicatedSorted(bigrams)
        let sortedTri = deduplicatedSorted(trigrams)
        var out = Data(capacity: 20 + (sortedBi.count + sortedTri.count) * recordSize)
        func put32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { out.append(contentsOf: $0) } }
        func put64(_ v: UInt64) { withUnsafeBytes(of: v.littleEndian) { out.append(contentsOf: $0) } }

        put32(magic)
        put32(2)
        put32(UInt32(sortedBi.count))
        put32(UInt32(sortedTri.count))
        put32(0)
        for (h, s) in sortedBi {
            put64(h)
            put32(UInt32(bitPattern: s))
        }
        for (h, s) in sortedTri {
            put64(h)
            put32(UInt32(bitPattern: s))
        }
        return out
    }

    private static func deduplicatedSorted(_ items: [(UInt64, Int32)]) -> [(UInt64, Int32)] {
        var best: [UInt64: Int32] = [:]
        best.reserveCapacity(items.count)
        for (h, s) in items {
            if let existing = best[h] {
                if s > existing { best[h] = s }
            } else {
                best[h] = s
            }
        }
        return best.sorted { $0.key < $1.key }.map { ($0.key, $0.value) }
    }
}
