import Foundation

/// Memory-mapped compressed 2-gram / 3-gram language model (`ngram.bin`).
///
/// Format ("T9NG", little-endian):
///   header    16 bytes: magic "T9NG" (UInt32), version 1 (UInt32), bigramCount (UInt32), trigramCount (UInt32)
///   bigrams   bigramCount × 12 bytes: (fnv1a64 hash of "w1\x1fw2", score Int32), sorted ascending by hash
///   trigrams  trigramCount × 12 bytes: (fnv1a64 hash of "w1\x1fw2\x1fw3", score Int32), sorted ascending by hash
///
/// Zero heap allocation per lookup and clean file-backed pages (0 MB dirty RAM).
struct MappedNGram: Sendable {
    static let magic: UInt32 = 0x474E_3954 // "T9NG"
    static let version: UInt32 = 1
    private static let headerSize = 16
    private static let recordSize = 12

    private static let fnvOffset: UInt64 = 14_695_981_039_346_656_037
    private static let fnvPrime: UInt64 = 1_099_511_628_211

    private let data: Data
    let bigramCount: Int
    let trigramCount: Int
    private let trigramsStart: Int

    init?(url: URL) {
        guard let data = try? Data(contentsOf: url, options: .alwaysMapped),
              data.count >= Self.headerSize else { return nil }
        let (magic, ver, bi, tri) = data.withUnsafeBytes { p in
            (Self.u32(p, 0), Self.u32(p, 4), Int(Self.u32(p, 8)), Int(Self.u32(p, 12)))
        }
        let trigramsStart = Self.headerSize + bi * Self.recordSize
        let totalSize = trigramsStart + tri * Self.recordSize
        guard magic == Self.magic, ver == Self.version, totalSize <= data.count else { return nil }
        self.data = data
        self.bigramCount = bi
        self.trigramCount = tri
        self.trigramsStart = trigramsStart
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
           let s = lookup(hash: Self.hash3(prev2, prev1, word), start: trigramsStart, count: trigramCount) {
            return Double(s)
        }
        if let prev1, !prev1.isEmpty, bigramCount > 0,
           let s = lookup(hash: Self.hash2(prev1, word), start: Self.headerSize, count: bigramCount) {
            return Double(s)
        }
        return 0
    }

    func bigramScore(_ w1: String, _ w2: String) -> Int32? {
        guard bigramCount > 0 else { return nil }
        return lookup(hash: Self.hash2(w1, w2), start: Self.headerSize, count: bigramCount)
    }

    func trigramScore(_ w1: String, _ w2: String, _ w3: String) -> Int32? {
        guard trigramCount > 0 else { return nil }
        return lookup(hash: Self.hash3(w1, w2, w3), start: trigramsStart, count: trigramCount)
    }

    private func lookup(hash target: UInt64, start: Int, count: Int) -> Int32? {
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
        var out = Data(capacity: headerSize + (sortedBi.count + sortedTri.count) * recordSize)
        func put32(_ v: UInt32) { withUnsafeBytes(of: v.littleEndian) { out.append(contentsOf: $0) } }
        func put64(_ v: UInt64) { withUnsafeBytes(of: v.littleEndian) { out.append(contentsOf: $0) } }

        put32(magic)
        put32(version)
        put32(UInt32(sortedBi.count))
        put32(UInt32(sortedTri.count))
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
