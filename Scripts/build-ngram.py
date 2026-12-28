#!/usr/bin/env python3
"""Build Resources/chewing/ngram.bin (T9NG v2 memory-mapped 2-gram / 3-gram + offline predictions).

Derives 2-gram/3-gram word transitions and a forward next-word prediction index from:
  1. Multi-syllable phrases in taiwan_phrases.dict.yaml and chewing_base.dict.yaml.
  2. Scripts/data/taiwan_corpus.txt (if present) and any additional --corpus paths.

Binary format ("T9NG", little-endian, version 2):
  header      20 bytes: magic "T9NG" (u32), version 2 (u32), bigramCount (u32),
                        trigramCount (u32), predKeyCount (u32)
  bigrams     bigramCount  * 12 bytes: (fnv1a64("w1\x1fw2") u64, score i32) sorted by hash
  trigrams    trigramCount * 12 bytes: (fnv1a64("w1\x1fw2\x1fw3") u64, score i32) sorted by hash
  predKeys    predKeyCount * 16 bytes: (fnv1a64(prevWord) u64, firstValIdx u32, valCount u32) sorted by hash
  predValues  totalVals    * 8 bytes:  (strOff u32, strLen u32) ordered best-first per key
  strings     UTF-8 blob (interned deduplicated strings; strOff relative to strings start)
"""
from __future__ import annotations

import argparse
import math
import re
import struct
from collections import defaultdict
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DICT_DIR = ROOT / "Resources" / "chewing"
DEFAULT_DICTS = [
    DICT_DIR / "taiwan_phrases.dict.yaml",
    DICT_DIR / "chewing_base.dict.yaml",
]
DEFAULT_CORPUS = ROOT / "Scripts" / "data" / "taiwan_corpus.txt"
DEFAULT_OUT = DICT_DIR / "ngram.bin"

MAGIC = 0x474E3954  # "T9NG"
VERSION = 2
FNV_OFFSET = 14695981039346656037
FNV_PRIME = 1099511628211
MASK64 = 0xFFFFFFFFFFFFFFFF

CLAUSE_SPLIT_RE = re.compile(r"[\s，。！？、；：「」『』（）\(\)\[\],.!?;:/|—…]+")
CJK_RE = re.compile(r"^[\u3400-\u4dbf\u4e00-\u9fff]+$")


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


def is_cjk_word(word: str) -> bool:
    return bool(word) and bool(CJK_RE.match(word))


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


def segment_clause(text: str, vocab: dict[str, int], max_len: int = 4) -> list[str]:
    """Segment a clause using maximum matching biased to prefer natural 1-4 char words."""
    tokens: list[str] = []
    i = 0
    n = len(text)
    while i < n:
        matched = None
        for length in range(min(max_len, n - i), 0, -1):
            sub = text[i : i + length]
            if sub in vocab and (length == 1 or vocab[sub] >= 10):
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
    dict_bi: dict[tuple[str, str], float],
    dict_tri: dict[tuple[str, str, str], float],
    pred_scores: dict[str, dict[str, float]],
) -> None:
    for word, weight in vocab.items():
        n = len(word)
        if n < 2 or weight <= 0:
            continue
        contrib = max(1.0, math.log1p(weight))
        # 2-gram splits (sub-word transitions)
        for k in range(1, n):
            left, right = word[:k], word[k:]
            if left in vocab and right in vocab:
                dict_bi[(left, right)] += contrib
                if weight >= 200 and 1 <= len(left) <= 3 and 1 <= len(right) <= 4:
                    if is_cjk_word(left) and is_cjk_word(right):
                        sc = math.log1p(weight) * 50.0
                        prev_sc = pred_scores[left].get(right, 0.0)
                        if sc > prev_sc:
                            pred_scores[left][right] = sc
        # 3-gram splits for >= 3 char phrases
        if n >= 3:
            for i in range(1, n - 1):
                w1 = word[:i]
                if w1 not in vocab:
                    continue
                for j in range(i + 1, n):
                    w2, w3 = word[i:j], word[j:]
                    if w2 in vocab and w3 in vocab:
                        dict_tri[(w1, w2, w3)] += contrib


def collect_from_corpus(
    corpus_path: Path,
    vocab: dict[str, int],
    corpus_bi: dict[tuple[str, str], float],
    corpus_tri: dict[tuple[str, str, str], float],
    pred_scores: dict[str, dict[str, float]],
) -> int:
    sentence_count = 0
    with corpus_path.open("r", encoding="utf-8") as f:
        for raw_line in f:
            line = raw_line.strip()
            if not line or line.startswith("#"):
                continue
            sentence_count += 1
            for clause in CLAUSE_SPLIT_RE.split(line):
                clause = clause.strip()
                if not clause:
                    continue
                tokens = segment_clause(clause, vocab)
                for idx in range(len(tokens) - 1):
                    w1, w2 = tokens[idx], tokens[idx + 1]
                    corpus_bi[(w1, w2)] += 1.0
                    if idx + 2 < len(tokens):
                        w3 = tokens[idx + 2]
                        corpus_tri[(w1, w2, w3)] += 1.0
                    # Also record useful phrase-level transitions for short multi-char words
                    if is_cjk_word(w1) and is_cjk_word(w2) and len(w2) <= 6:
                        pred_scores[w1][w2] = pred_scores[w1].get(w2, 0.0) + 1000.0
                # Also index boundary-free character-level prefix -> next-word from short phrases
                # so single-word queries like "今天" -> "天氣" / "吃" -> "晚餐" fire cleanly.
                if 2 <= len(tokens) <= 4:
                    for idx in range(len(tokens) - 1):
                        w1 = tokens[idx]
                        tail = "".join(tokens[idx + 1 : min(idx + 3, len(tokens))])
                        if is_cjk_word(w1) and is_cjk_word(tail) and 2 <= len(tail) <= 4 and tail in vocab:
                            pred_scores[w1][tail] = pred_scores[w1].get(tail, 0.0) + 600.0
    return sentence_count


def merge_transition_scores(
    dict_counts: dict[tuple[str, ...], float],
    corpus_counts: dict[tuple[str, ...], float],
    dict_min: float,
    dict_base: int,
    dict_scale: float,
    dict_cap: int,
    corpus_base: int,
    corpus_scale: float,
    corpus_cap: int,
    max_entries: int,
) -> list[tuple[int, int]]:
    scored: dict[tuple[str, ...], int] = {}

    for parts, val in dict_counts.items():
        if val >= dict_min:
            sc = min(dict_cap, int(dict_base + math.log1p(val) * dict_scale))
            scored[parts] = sc

    for parts, cnt in corpus_counts.items():
        if cnt >= 1.0:
            sc = min(corpus_cap, int(corpus_base + math.log1p(cnt) * corpus_scale))
            if parts not in scored or sc > scored[parts]:
                scored[parts] = sc

    # Keep highest-scoring transitions first (corpus entries always survive pruning)
    ranked = sorted(scored.items(), key=lambda kv: kv[1], reverse=True)
    if max_entries > 0:
        ranked = ranked[:max_entries]

    hashed: dict[int, int] = {}
    for parts, sc in ranked:
        h = fnv1a64_parts(*parts)
        if h not in hashed or sc > hashed[h]:
            hashed[h] = sc
    return sorted(hashed.items(), key=lambda kv: kv[0])


def build_pred_index(
    pred_scores: dict[str, dict[str, float]],
    vocab: dict[str, int],
    max_keys: int = 40_000,
    max_per_key: int = 8,
) -> list[tuple[int, str, list[str]]]:
    entries: list[tuple[float, int, str, list[str]]] = []
    seen_hashes: set[int] = set()
    for prev_word, followers in pred_scores.items():
        if not followers or not is_cjk_word(prev_word):
            continue
        ranked_followers = sorted(
            followers.items(),
            key=lambda kv: (kv[1] + math.log1p(max(vocab.get(kv[0], 0), 0)) * 5.0),
            reverse=True,
        )
        top_words = [w for w, _ in ranked_followers[:max_per_key]]
        if not top_words:
            continue
        top_score = ranked_followers[0][1]
        h = fnv1a64_parts(prev_word)
        entries.append((top_score, h, prev_word, top_words))

    entries.sort(key=lambda item: item[0], reverse=True)
    deduped: list[tuple[int, str, list[str]]] = []
    for _, h, prev_word, top_words in entries:
        if h in seen_hashes:
            continue
        seen_hashes.add(h)
        deduped.append((h, prev_word, top_words))
        if len(deduped) >= max_keys:
            break

    deduped.sort(key=lambda item: item[0])
    return deduped


def encode_t9ng_v2(
    bigrams: list[tuple[int, int]],
    trigrams: list[tuple[int, int]],
    pred_index: list[tuple[int, str, list[str]]],
) -> bytes:
    pred_keys_buf = bytearray()
    pred_vals_buf = bytearray()
    strings_buf = bytearray()
    interned: dict[str, tuple[int, int]] = {}

    def intern(word: str) -> tuple[int, int]:
        if word in interned:
            return interned[word]
        raw = word.encode("utf-8")
        off = len(strings_buf)
        strings_buf.extend(raw)
        pair = (off, len(raw))
        interned[word] = pair
        return pair

    val_idx = 0
    for h, _prev_word, followers in pred_index:
        pred_keys_buf.extend(struct.pack("<QII", h, val_idx, len(followers)))
        for fw in followers:
            off, ln = intern(fw)
            pred_vals_buf.extend(struct.pack("<II", off, ln))
            val_idx += 1

    buf = bytearray(struct.pack("<5I", MAGIC, VERSION, len(bigrams), len(trigrams), len(pred_index)))
    for h, s in bigrams:
        buf.extend(struct.pack("<Qi", h, s))
    for h, s in trigrams:
        buf.extend(struct.pack("<Qi", h, s))
    buf.extend(pred_keys_buf)
    buf.extend(pred_vals_buf)
    buf.extend(strings_buf)
    return bytes(buf)


def verify_t9ng(
    data: bytes,
    sample_bi: list[tuple[int, int]],
    sample_tri: list[tuple[int, int]],
    sample_pred: list[tuple[int, str, list[str]]],
) -> None:
    magic, ver, bi_cnt, tri_cnt, pred_cnt = struct.unpack_from("<5I", data, 0)
    assert magic == MAGIC and ver == VERSION
    bi_start = 20
    tri_start = bi_start + bi_cnt * 12
    pred_keys_start = tri_start + tri_cnt * 12
    pred_vals_start = pred_keys_start + pred_cnt * 16
    total_vals = sum(len(f) for _, _, f in sample_pred)
    strings_start = pred_vals_start + total_vals * 8
    assert strings_start <= len(data)

    def lookup_score(target_hash: int, start: int, count: int) -> int | None:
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

    def lookup_preds(target_hash: int) -> list[str]:
        lo, hi = 0, pred_cnt
        while lo < hi:
            mid = (lo + hi) >> 1
            h, first, cnt = struct.unpack_from("<QII", data, pred_keys_start + mid * 16)
            if h == target_hash:
                out = []
                for idx in range(first, first + cnt):
                    off, ln = struct.unpack_from("<II", data, pred_vals_start + idx * 8)
                    out.append(data[strings_start + off : strings_start + off + ln].decode("utf-8"))
                return out
            if h < target_hash:
                lo = mid + 1
            else:
                hi = mid
        return []

    for h, expected in sample_bi[:50]:
        assert lookup_score(h, bi_start, bi_cnt) == expected
    for h, expected in sample_tri[:50]:
        assert lookup_score(h, tri_start, tri_cnt) == expected
    for h, word, expected in sample_pred[:50]:
        assert lookup_preds(h) == expected, f"pred mismatch for {word}: {lookup_preds(h)} != {expected}"


def main() -> None:
    parser = argparse.ArgumentParser(description="Build memory-mapped ngram.bin (T9NG v2)")
    parser.add_argument("--corpus", type=Path, action="append", default=[], help="Optional text corpus")
    parser.add_argument("--out", type=Path, default=DEFAULT_OUT, help="Output ngram.bin path")
    parser.add_argument("--max-bigrams", type=int, default=60_000)
    parser.add_argument("--max-trigrams", type=int, default=40_000)
    parser.add_argument("--max-pred-keys", type=int, default=40_000)
    parser.add_argument("--no-default-corpus", action="store_true")
    args = parser.parse_args()

    vocab = load_vocab(DEFAULT_DICTS)
    dict_bi: dict[tuple[str, str], float] = defaultdict(float)
    dict_tri: dict[tuple[str, str, str], float] = defaultdict(float)
    corpus_bi: dict[tuple[str, str], float] = defaultdict(float)
    corpus_tri: dict[tuple[str, str, str], float] = defaultdict(float)
    pred_scores: dict[str, dict[str, float]] = defaultdict(dict)

    collect_from_dict(vocab, dict_bi, dict_tri, pred_scores)

    corpora = list(args.corpus)
    if not args.no_default_corpus and DEFAULT_CORPUS.exists() and DEFAULT_CORPUS not in corpora:
        corpora.insert(0, DEFAULT_CORPUS)

    total_sentences = 0
    for corpus in corpora:
        if corpus.exists():
            total_sentences += collect_from_corpus(corpus, vocab, corpus_bi, corpus_tri, pred_scores)

    bigrams = merge_transition_scores(
        dict_counts=dict_bi,
        corpus_counts=corpus_bi,
        dict_min=5.0,
        dict_base=400,
        dict_scale=500.0,
        dict_cap=2_000,
        corpus_base=1_400,
        corpus_scale=900.0,
        corpus_cap=4_500,
        max_entries=args.max_bigrams,
    )
    trigrams = merge_transition_scores(
        dict_counts=dict_tri,
        corpus_counts=corpus_tri,
        dict_min=5.0,
        dict_base=800,
        dict_scale=650.0,
        dict_cap=3_000,
        corpus_base=2_200,
        corpus_scale=1_100.0,
        corpus_cap=6_000,
        max_entries=args.max_trigrams,
    )
    pred_index = build_pred_index(pred_scores, vocab, max_keys=args.max_pred_keys, max_per_key=8)

    blob = encode_t9ng_v2(bigrams, trigrams, pred_index)
    verify_t9ng(blob, bigrams, trigrams, pred_index)

    args.out.parent.mkdir(parents=True, exist_ok=True)
    args.out.write_bytes(blob)
    print(
        f"build-ngram v2: vocab={len(vocab)}, corpus_lines={total_sentences}, "
        f"corpus_bi={len(corpus_bi)}, corpus_tri={len(corpus_tri)}, "
        f"bigrams={len(bigrams)}, trigrams={len(trigrams)}, pred_keys={len(pred_index)}, "
        f"size={len(blob) / (1024 * 1024):.2f} MB -> {args.out}"
    )


if __name__ == "__main__":
    main()
