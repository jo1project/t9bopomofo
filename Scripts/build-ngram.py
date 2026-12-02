#!/usr/bin/env python3
"""Build Resources/chewing/ngram.bin (T9NG v1 memory-mapped 2-gram / 3-gram model).

Derives 2-gram and 3-gram word transitions from:
  1. Multi-syllable phrases in taiwan_phrases.dict.yaml and chewing_base.dict.yaml
     (decomposing compound phrases into sub-word transitions).
  2. Optional plain-text Traditional Chinese corpora (--corpus path), segmented via
     maximum-matching against the dictionary.

Binary format ("T9NG", little-endian):
  header    16 bytes: magic "T9NG" (u32), version 1 (u32), bigramCount (u32), trigramCount (u32)
  bigrams   bigramCount * 12 bytes: (fnv1a64("w1\x1fw2"), score i32) sorted by hash
  trigrams  trigramCount * 12 bytes: (fnv1a64("w1\x1fw2\x1fw3"), score i32) sorted by hash
"""
from __future__ import annotations

import argparse
import bisect
import math
import struct
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DICT_DIR = ROOT / "Resources" / "chewing"
DEFAULT_DICTS = [
    DICT_DIR / "taiwan_phrases.dict.yaml",
    DICT_DIR / "chewing_base.dict.yaml",
]
DEFAULT_OUT = DICT_DIR / "ngram.bin"

MAGIC = 0x474E3954  # "T9NG"
VERSION = 1
FNV_OFFSET = 14695981039346656037
FNV_PRIME = 1099511628211
MASK64 = 0xFFFFFFFFFFFFFFFF


def fnv1a64_parts(*parts: str) -> int:
    h = FNV_OFFSET
    for idx, part in enumerate(parts):
        if idx > 0:
            h ^= 0x1F
            h = (h * FNV_PRIME) & MASK64
        for b in part.encode("utf-8"):
            h ^= b
            h = (h * FNV_PRIME) & MASK64
    return h


def load_vocab(paths: list[Path]) -> dict[str, int]:
    vocab: dict[str, int] = {}
    for path in paths:
        if not path.exists():
            continue
        past_header = False
        for line in path.read_text(encoding="utf-8").splitlines():
            if not past_header:
                if line.strip() == "...":
                    past_header = True
                continue
            s = line.strip()
            if not s or s.startswith("#"):
                continue
            cols = line.split("\t")
            if len(cols) < 2:
                continue
            word = cols[0]
            if not word:
                continue
            weight = 1000
            if len(cols) >= 3:
                t = cols[2].strip()
                try:
                    weight = int(float(t[:-1]) * 100) if t.endswith("%") else int(float(t))
                except ValueError:
                    weight = 1000
            if word not in vocab or weight > vocab[word]:
                vocab[word] = weight
    return vocab


def segment_text(text: str, vocab: dict[str, int], max_len: int = 6) -> list[str]:
    tokens: list[str] = []
    i = 0
    n = len(text)
    while i < n:
        ch = text[i]
        if ch.isspace():
            i += 1
            continue
        matched = None
        for length in range(min(max_len, n - i), 0, -1):
            sub = text[i : i + length]
            if sub in vocab:
                matched = sub
                break
        if matched is not None:
            tokens.append(matched)
            i += len(matched)
        else:
            i += 1
    return tokens


def collect_from_dict(
    vocab: dict[str, int],
    bi_counts: dict[tuple[str, str], float],
    tri_counts: dict[tuple[str, str, str], float],
) -> None:
    for word, weight in vocab.items():
        n = len(word)
        if n < 2 or weight <= 0:
            continue
        # Weight contribution: log1p dampens huge corpus outliers
        contrib = max(1.0, math.log1p(weight))
        # 2-gram splits (especially useful for 2-4 char phrases -> sub-word transitions)
        for k in range(1, n):
            left, right = word[:k], word[k:]
            if left in vocab and right in vocab:
                bi_counts[(left, right)] += contrib
        # 3-gram splits for >= 3 char phrases
        if n >= 3:
            for i in range(1, n - 1):
                w1 = word[:i]
                if w1 not in vocab:
                    continue
                for j in range(i + 1, n):
                    w2, w3 = word[i:j], word[j:]
                    if w2 in vocab and w3 in vocab:
                        tri_counts[(w1, w2, w3)] += contrib


def collect_from_corpus(
    corpus_path: Path,
    vocab: dict[str, int],
    bi_counts: dict[tuple[str, str], float],
    tri_counts: dict[tuple[str, str, str], float],
) -> None:
    with corpus_path.open("r", encoding="utf-8") as f:
        for line in f:
            tokens = segment_text(line.strip(), vocab)
            for idx in range(len(tokens) - 1):
                bi_counts[(tokens[idx], tokens[idx + 1])] += 10.0
                if idx + 2 < len(tokens):
                    tri_counts[(tokens[idx], tokens[idx + 1], tokens[idx + 2])] += 15.0


def scale_scores(
    counts: dict[tuple[str, ...], float],
    min_count: float,
    base: int,
    scale: float,
    cap: int,
    max_entries: int,
) -> list[tuple[int, int]]:
    filtered = [(k, v) for k, v in counts.items() if v >= min_count]
    filtered.sort(key=lambda kv: kv[1], reverse=True)
    if max_entries > 0:
        filtered = filtered[:max_entries]

    hashed: dict[int, int] = {}
    for parts, val in filtered:
        h = fnv1a64_parts(*parts)
        score = min(cap, int(base + math.log1p(val) * scale))
        if h not in hashed or score > hashed[h]:
            hashed[h] = score
    return sorted(hashed.items(), key=lambda kv: kv[0])


def encode_t9ng(bigrams: list[tuple[int, int]], trigrams: list[tuple[int, int]]) -> bytes:
    buf = bytearray(struct.pack("<4I", MAGIC, VERSION, len(bigrams), len(trigrams)))
    for h, s in bigrams:
        buf.extend(struct.pack("<Qi", h, s))
    for h, s in trigrams:
        buf.extend(struct.pack("<Qi", h, s))
    return bytes(buf)


def verify_t9ng(data: bytes, sample_bi: list[tuple[int, int]], sample_tri: list[tuple[int, int]]) -> None:
    magic, ver, bi_cnt, tri_cnt = struct.unpack_from("<4I", data, 0)
    assert magic == MAGIC and ver == VERSION
    assert len(data) == 16 + (bi_cnt + tri_cnt) * 12

    def lookup(target_hash: int, start: int, count: int) -> int | None:
        lo, hi = 0, count
        while lo < hi:
            mid = (lo + hi) >> 1
            h, s = struct.unpack_from("<Qi", data, start + mid * 12)
            if h == target_hash:
                return s
            if h < target_hash:
                lo = mid + 1
            else:
                hi = mid
        return None

    for h, expected in sample_bi[:50]:
        assert lookup(h, 16, bi_cnt) == expected
    tri_start = 16 + bi_cnt * 12
    for h, expected in sample_tri[:50]:
        assert lookup(h, tri_start, tri_cnt) == expected


def main() -> None:
    parser = argparse.ArgumentParser(description="Build memory-mapped ngram.bin")
    parser.add_argument("--corpus", type=Path, action="append", default=[], help="Optional text corpus")
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT, help="Output ngram.bin path")
    parser.add_argument("--max-bigrams", type=int, default=300_000)
    parser.add_argument("--max-trigrams", type=int, default=200_000)
    args = parser.parse_args()

    vocab = load_vocab(DEFAULT_DICTS)
    bi_counts: dict[tuple[str, str], float] = defaultdict(float)
    tri_counts: dict[tuple[str, str, str], float] = defaultdict(float)

    collect_from_dict(vocab, bi_counts, tri_counts)
    for corpus in args.corpus:
        if corpus.exists():
            collect_from_corpus(corpus, vocab, bi_counts, tri_counts)

    bigrams = scale_scores(bi_counts, min_count=5.0, base=1_500, scale=1_800.0, cap=16_000, max_entries=args.max_bigrams)
    trigrams = scale_scores(tri_counts, min_count=5.0, base=3_000, scale=2_400.0, cap=24_000, max_entries=args.max_trigrams)

    blob = encode_t9ng(bigrams, trigrams)
    verify_t9ng(blob, bigrams, trigrams)

    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_bytes(blob)
    print(
        f"build-ngram: vocab={len(vocab)}, bigrams={len(bigrams)}, trigrams={len(trigrams)}, "
        f"size={len(blob) / (1024 * 1024):.2f} MB -> {args.out}"
    )


if __name__ == "__main__":
    main()
