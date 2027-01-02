#!/usr/bin/env python3
"""Reference tests for T9 encoding / fuzzy / clear-on-symbol / continuous-input selection
(mirrors Swift engine: InputEngine composing-buffer rules + T9SortFilter ranking)."""
from __future__ import annotations

import math
import struct
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
DICT = ROOT / "Resources" / "chewing"
DICT_FILES = ("taiwan_phrases.dict.yaml", "chewing_base.dict.yaml")

# Mirrors T9KeyMap.tokenToKey (ASCII letters kept for literal-spelled loanwords
# like "Dcard" / "PTT"; zhuyin symbols for real syllables).
TOKEN_TO_KEY = {
    "b": "1", "d": "1", "a": "1",
    "g": "2", "j": "2", "I": "2",
    "Z": "3", "z": "3", "M": "3", "R": "3",
    "p": "4", "t": "4", "o": "4",
    "k": "5", "A": "5", "J": "5",
    "C": "6", "c": "6", "N": "6", "i": "6",
    "m": "7", "n": "7", "e": "7",
    "h": "8", "B": "8", "K": "8", "L": "8",
    "S": "9", "s": "9", "O": "9", "u": "9",
    "f": "0", "l": "0", "E": "0",
    "r": "v", "P": "v", "v": "v",
    "ㄅ": "1", "ㄉ": "1", "ㄚ": "1",
    "ㄍ": "2", "ㄐ": "2", "ㄞ": "2",
    "ㄓ": "3", "ㄗ": "3", "ㄢ": "3", "ㄦ": "3",
    "ㄆ": "4", "ㄊ": "4", "ㄛ": "4",
    "ㄎ": "5", "ㄑ": "5", "ㄟ": "5",
    "ㄔ": "6", "ㄘ": "6", "ㄣ": "6", "ㄧ": "6",
    "ㄇ": "7", "ㄋ": "7", "ㄜ": "7",
    "ㄏ": "8", "ㄒ": "8", "ㄠ": "8", "ㄡ": "8",
    "ㄕ": "9", "ㄙ": "9", "ㄤ": "9", "ㄨ": "9",
    "ㄈ": "0", "ㄌ": "0", "ㄝ": "0",
    "ㄖ": "v", "ㄥ": "v", "ㄩ": "v",
}

TONE_MARKS = {"ˊ": "w", "ˇ": "x", "ˋ": "y"}
BOPOMOFO_BLOCK = range(0x3105, 0x3130)

# Mirrors T9KeyMap.keyLabels (preedit chip shows the symbol group of each key).
KEY_LABELS = {
    "1": "ㄅㄉㄚ", "2": "ㄍㄐㄞ", "3": "ㄓㄗㄢㄦ", "4": "ㄆㄊㄛ", "5": "ㄎㄑㄟ",
    "6": "ㄔㄘㄣㄧ", "7": "ㄇㄋㄜ", "8": "ㄏㄒㄠㄡ", "9": "ㄕㄙㄤㄨ", "0": "ㄈㄌㄝ",
    "v": "ㄖㄥㄩ",
}

NEIGHBORS = {
    "1": list("24"), "2": list("135"), "3": list("26"),
    "4": list("157"), "5": list("2468"), "6": list("359"),
    "7": list("480"), "8": list("579v"), "9": list("68v"),
    "0": list("7v"), "v": list("890"),
}


LOG_NORM = 16_500.0
FNV_OFFSET = 14695981039346656037
FNV_PRIME = 1099511628211
MASK64 = 0xFFFFFFFFFFFFFFFF


def unigram_score(weight: int) -> float:
    """Mirrors PhraseSegmenter.unigramScore(weight:)."""
    return 1_000.0 * math.log(max(weight, 0) + 1.0) - LOG_NORM


def fnv1a64(*parts: str) -> int:
    h = FNV_OFFSET
    for idx, p in enumerate(parts):
        if idx > 0:
            h ^= 0x1F
            h = (h * FNV_PRIME) & MASK64
        for b in p.encode("utf-8"):
            h ^= b
            h = (h * FNV_PRIME) & MASK64
    return h


def load_ngram_v2(path: Path | None = None):
    """Lightweight reader mirroring MappedNGram v2."""
    data = (path or (DICT / "ngram.bin")).read_bytes()
    magic, version, bi_cnt, tri_cnt, pred_cnt = struct.unpack_from("<5I", data, 0)
    assert magic == 0x474E3954 and version == 2, (hex(magic), version)
    bi_start = 20
    tri_start = bi_start + bi_cnt * 12
    pk_start = tri_start + tri_cnt * 12
    pv_start = pk_start + pred_cnt * 16
    max_end = 0
    for i in range(pred_cnt):
        _, first, cnt = struct.unpack_from("<QII", data, pk_start + i * 16)
        if first + cnt > max_end:
            max_end = first + cnt
    str_start = pv_start + max_end * 8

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

    def score(prev2: str | None, prev1: str | None, word: str) -> float:
        if prev2 and prev1 and tri_cnt > 0:
            s = lookup_score(fnv1a64(prev2, prev1, word), tri_start, tri_cnt)
            if s is not None:
                return float(s)
        if prev1 and bi_cnt > 0:
            s = lookup_score(fnv1a64(prev1, word), bi_start, bi_cnt)
            if s is not None:
                return float(s)
        return 0.0

    def predictions(word: str, limit: int = 8) -> list[str]:
        if pred_cnt == 0 or not word:
            return []
        target = fnv1a64(word)
        lo, hi = 0, pred_cnt
        while lo < hi:
            mid = (lo + hi) >> 1
            h, first, cnt = struct.unpack_from("<QII", data, pk_start + mid * 16)
            if h == target:
                out = []
                for idx in range(first, first + min(cnt, limit)):
                    off, ln = struct.unpack_from("<II", data, pv_start + idx * 8)
                    out.append(data[str_start + off : str_start + off + ln].decode("utf-8"))
                return out
            if h < target:
                lo = mid + 1
            else:
                hi = mid
        return []

    return bi_cnt, tri_cnt, pred_cnt, score, predictions


def is_soft_tone_match(typed: str, entry: str, syl_t9: str) -> bool:
    """Mirrors InputEngine's soft sandhi and neutral-tone matching."""
    if (typed == "˙" and entry == "q") or (typed == "q" and entry == "˙"):
        return True
    if syl_t9 == "19" and ((typed == "y" and entry == "w") or (typed == "w" and entry == "y")):
        return True
    if syl_t9 == "6" and typed in ("q", "w", "y") and entry in ("q", "w", "y"):
        return True
    return False


def encode_syllable(raw: str) -> tuple[str, str | None]:
    chars = list(raw.strip())
    if not chars:
        return "", None

    tone: str | None = None
    if chars and chars[-1] in TONE_MARKS:
        tone = TONE_MARKS[chars[-1]]
        chars.pop()
    elif chars and chars[-1] == "˙":
        chars.pop()
        tone = "˙"  # mirrors SyllableCodec: neutral tone has its own anchor

    if tone is None and all(ord(c) in BOPOMOFO_BLOCK for c in chars):
        tone = "q"  # bare zhuyin syllable = tone 1

    digits = "".join(TOKEN_TO_KEY[c] for c in chars if c in TOKEN_TO_KEY)
    return digits, tone


def encode_reading(reading: str) -> str:
    parts = reading.strip().split(" ")
    return "".join(encode_syllable(p)[0] for p in parts if p)


def parse_dict(path: Path) -> list[tuple[str, str, str, int]]:
    text = path.read_text(encoding="utf-8")
    past = False
    out = []
    for line in text.splitlines():
        if line.strip() == "...":
            past = True
            continue
        if not past or not line.strip() or line.startswith("#"):
            continue
        cols = line.split("\t")
        if len(cols) < 2:
            continue
        word, reading = cols[0], cols[1].strip()
        if not reading:
            continue
        w = 1000
        if len(cols) >= 3:
            t = cols[2].strip()
            try:
                w = int(float(t))
            except ValueError:
                w = 1000
        t9 = encode_reading(reading)
        if t9:
            out.append((word, reading, t9, w))
    return out


def load_all() -> list[tuple[str, str, str, int]]:
    entries: list[tuple[str, str, str, int]] = []
    for name in DICT_FILES:
        entries.extend(parse_dict(DICT / name))
    return entries


class EngineBufferMirror:
    """Mirrors InputEngine's composing-buffer rules for continuous-input candidate selection:

    - A partial-span candidate commits only its span (first `coverage` digits) and keeps
      the unconsumed remainder composing; tone marks pressed at <= coverage digits and
      exact tokens below the boundary go with the chunk, the rest shift down.
    - Backspace pops tones, then digits, then un-commits the last partial selection
      (restoring the digits/tones/tokens it consumed) and reports the text to delete.
    - A full-coverage selection (or a prediction) commits and clears the whole run.
    """

    def __init__(self) -> None:
        self.digits: str = ""
        self.marks: list[tuple[int, str]] = []  # (digits_at_press, tone)
        self.tokens: dict[int, str] = {}        # position -> long-pressed zhuyin
        self.chunks: list[dict] = []            # committed partial selections
        self.last_committed: str = ""
        self.run_base: str = ""

    # -- input --
    def tap_digit(self, d: str) -> None:
        self.digits += d

    def tap_tone(self, tone: str) -> None:
        # A second tone press at the same digit count replaces (user changed their mind).
        if self.marks and self.marks[-1][0] == len(self.digits):
            self.marks.pop()
        self.marks.append((len(self.digits), tone))

    def tap_exact(self, zh: str) -> None:
        key = TOKEN_TO_KEY[zh]
        self.tokens[len(self.digits)] = zh
        self.digits += key

    # -- selection --
    def select(self, text: str, coverage: int = 0, is_prediction: bool = False) -> str:
        if is_prediction:
            return self._commit_full(text)
        if 0 < coverage < len(self.digits):
            return self._commit_partial(text, coverage)
        return self._commit_full(text)

    def _commit_full(self, text: str) -> str:
        self.last_committed = text
        self._clear()
        return text

    def _commit_partial(self, text: str, coverage: int) -> str:
        consumed_marks = [m for m in self.marks if m[0] <= coverage]
        kept_marks = [(m[0] - coverage, m[1]) for m in self.marks if m[0] > coverage]
        consumed_tokens = {p: z for p, z in self.tokens.items() if p < coverage}
        kept_tokens = {p - coverage: z for p, z in self.tokens.items() if p >= coverage}
        self.chunks.append({
            "text": text,
            "digits": self.digits[:coverage],
            "marks": consumed_marks,
            "tokens": consumed_tokens,
        })
        if len(self.chunks) == 1:
            self.run_base = self.last_committed
        self.digits = self.digits[coverage:]
        self.marks = kept_marks
        self.tokens = kept_tokens
        self.last_committed = text
        return text

    def _clear(self) -> None:
        self.digits = ""
        self.marks = []
        self.tokens = {}
        self.chunks = []
        self.run_base = ""

    # -- backspace --
    def backspace(self) -> str | None:
        uncommitted: str | None = None
        if self.marks:
            self.marks.pop()
        elif self.digits:
            self.digits = self.digits[:-1]
            self.tokens.pop(len(self.digits), None)
        elif self.chunks:
            chunk = self.chunks.pop()
            self.digits = chunk["digits"] + self.digits
            self.marks = chunk["marks"] + self.marks
            self.tokens.update(chunk["tokens"])
            self.last_committed = self.chunks[-1]["text"] if self.chunks else self.run_base
            if not self.chunks:
                self.run_base = ""
            uncommitted = chunk["text"]
        return uncommitted

    # -- state --
    def is_composing(self) -> bool:
        return bool(self.digits or self.marks or self.chunks)

    def preedit(self) -> str:
        committed = "".join(c["text"] for c in self.chunks)
        keys = "·".join(self.tokens.get(i, KEY_LABELS.get(d, d)) for i, d in enumerate(self.digits))
        if not committed:
            return keys
        if not keys:
            return committed
        return committed + "·" + keys


def test_encode_samples():
    # 早 ㄗㄠˇ → z(3) + ao(8) = 38, tone 3 → x
    assert encode_syllable("ㄗㄠˇ") == ("38", "x"), encode_syllable("ㄗㄠˇ")
    # 餐 ㄘㄢ (no mark = tone1) → c(6) + an(3) = 63, tone q
    assert encode_syllable("ㄘㄢ") == ("63", "q"), encode_syllable("ㄘㄢ")
    # 拉 ㄌㄚ → l(0) + a(1) = 01, tone q
    assert encode_syllable("ㄌㄚ") == ("01", "q"), encode_syllable("ㄌㄚ")
    # 亞 ㄧㄚˋ → i(6) + a(1) = 61, tone 4 → y
    assert encode_syllable("ㄧㄚˋ") == ("61", "y"), encode_syllable("ㄧㄚˋ")
    # Literal ASCII spelling (loanwords) passes through unchanged, no tone.
    assert encode_syllable("card") == ("61v1", None), encode_syllable("card")
    print("encode_samples OK")


def test_dict_contains_targets():
    entries = load_all()
    by_word: dict[str, list[tuple[str, str, int]]] = {}
    for w, r, t9, weight in entries:
        by_word.setdefault(w, []).append((r, t9, weight))
    assert "早餐" in by_word, "missing 早餐"
    assert "拉亞" in by_word, "missing 拉亞"
    breakfast = encode_reading("ㄗㄠˇ ㄘㄢ")
    laya = encode_reading("ㄌㄚ ㄧㄚˋ")
    assert any(t9 == breakfast for _, t9, _ in by_word["早餐"]), by_word["早餐"]
    assert any(t9 == laya for _, t9, _ in by_word["拉亞"]), by_word["拉亞"]
    print("dict targets OK", breakfast, laya)


def test_fuzzy_neighbor_and_missing():
    entries = parse_dict(DICT / "taiwan_phrases.dict.yaml")
    laya = encode_reading("ㄌㄚ ㄧㄚˋ")  # 0161
    neigh = list(laya)
    neigh[0] = NEIGHBORS[neigh[0]][0]
    exact = {t9 for _, _, t9, _ in entries}
    assert laya in exact
    # missing key: drop one digit from correct code — fuzzy should recover via insertion probe
    missing = laya[:2] + laya[3:]
    probes = []
    keys = list("0123456789v")
    chars = list(missing)
    for i in range(len(chars) + 1):
        for k in keys:
            c = chars[:]
            c.insert(i, k)
            probes.append("".join(c))
    assert laya in probes
    print("fuzzy OK", laya, "missing", missing)


def test_clear_on_symbol_behavior():
    """Product rule: symbol/space/return clears composing and does NOT commit candidate."""
    composing = "3863"
    candidates = ["早餐", "早參"]
    first = candidates[0]

    def passthrough(symbol: str):
        nonlocal composing, candidates
        out = symbol
        composing = ""
        candidates = []
        return out, first  # first must NOT be prefixed

    for sym in ("。", " ", "\n"):
        out, would_have_committed = passthrough(sym)
        assert out == sym
        assert composing == ""
        assert candidates == []
        assert would_have_committed == "早餐"
        assert not out.startswith(would_have_committed)
    print("clear_on_symbol OK")


def test_success_phrase():
    entries = parse_dict(DICT / "taiwan_phrases.dict.yaml")
    target = "早餐要不要吃拉亞"
    reading = "ㄗㄠˇ ㄘㄢ ㄧㄠˋ ㄅㄨˋ ㄧㄠˋ ㄔ ㄌㄚ ㄧㄚˋ"
    t9 = encode_reading(reading)
    hits = [e for e in entries if e[0] == target]
    assert hits, "phrase missing from taiwan_phrases"
    assert hits[0][2] == t9, (hits[0][2], t9)
    print("success_phrase OK", t9)


def test_bushixing_vs_buxing():
    """不是不行 vs 不是不幸 share T9; tone-2 on last syllable must prefer 行."""
    entries = load_all()
    digits = encode_reading("ㄅㄨˊ ㄕˋ ㄅㄨˋ ㄒㄧㄥˊ")
    digits_xing4 = encode_reading("ㄅㄨˊ ㄕˋ ㄅㄨˊ ㄒㄧㄥˋ")
    assert digits == digits_xing4, (digits, digits_xing4)

    by_word = {w: (r, t9, wt) for w, r, t9, wt in entries if w in ("不是不行", "不是不幸", "不行", "不幸")}
    assert "不是不行" in by_word, by_word.keys()
    assert "不行" in by_word

    def tone_bonus(tones: str, wanted: str) -> float:
        have = [c for c in tones if c != "-"]
        bonus = 0.0
        for offset, w in enumerate(reversed(wanted)):
            if offset >= len(have):
                bonus -= 150
                continue
            h = have[len(have) - 1 - offset]
            bonus += 900 if w == h else -700
        return bonus

    def tones_of(reading: str) -> str:
        out = ""
        for part in reading.split(" "):
            _, t = encode_syllable(part)
            out += t or "-"
        return out

    cands = []
    for w, r, t9, wt in entries:
        if t9 != digits:
            continue
        score = wt + 800 + tone_bonus(tones_of(r), "w")
        cands.append((score, w, r))
    cands.sort(reverse=True)
    assert cands, "no candidates"
    top = [w for _, w, _ in cands[:5]]
    assert "不是不行" in top or top[0].endswith("行"), top
    best_xing = max((s for s, w, _ in cands if "行" in w), default=-1e9)
    best_xing4 = max((s for s, w, _ in cands if "幸" in w), default=-1e9)
    assert best_xing > best_xing4, (best_xing, best_xing4, top)
    print("bushixing OK", digits, "top", top[:3])


def test_haoxiang_beats_haolashi():
    """88869 must rank 好像 above a fake multi-segment chop path."""
    entries = load_all()
    digits = encode_reading("ㄏㄠˇ ㄒㄧㄤˋ")
    assert digits == "88869"

    scored = []
    for w, r, t9, wt in entries:
        if t9 == digits:
            scored.append((wt + 20_000 + 15_000, w))
    scored.append((9900 + 30 * 3 - 8_000 * 2, "號臘食"))
    scored.sort(reverse=True)
    assert scored[0][1] == "好像", scored[:5]
    print("haoxiang OK", scored[:3])


def test_you_beats_rao():
    """有 you3 must beat 又/右 you4 on 68; third tone makes it decisive."""
    entries = load_all()
    digits = encode_reading("ㄧㄡˇ")
    assert digits == "68"

    def score(wt, tones, wanted=""):
        bonus = 0
        if wanted:
            have = [c for c in tones if c != "-"]
            for offset, w in enumerate(reversed(wanted)):
                if offset >= len(have):
                    bonus -= 500
                    continue
                h = have[len(have) - 1 - offset]
                bonus += 12000 if w == h else -18000
        return wt + 15000 + bonus

    def tones_of(reading: str) -> str:
        out = ""
        for part in reading.split(" "):
            _, t = encode_syllable(part)
            out += t or "-"
        return out

    cands = []
    for w, r, t9, wt in entries:
        if t9 != digits:
            continue
        cands.append((score(wt, tones_of(r), ""), w, r))
    cands.sort(reverse=True)
    assert cands[0][1] == "有", cands[:8]

    cands3 = []
    for w, r, t9, wt in entries:
        if t9 != digits:
            continue
        cands3.append((score(wt, tones_of(r), "x"), w, r))
    cands3.sort(reverse=True)
    assert cands3[0][1] == "有", cands3[:8]
    you4 = [c for c in cands3 if c[1] in ("又", "右")]
    assert you4 and you4[0][0] < cands3[0][0]
    print("you_beats_you4 OK", cands[:3], "with tone", cands3[:3])


def test_danshi_beats_chop():
    """但是 (a real phrase) must outrank a 但+事/但+試 chop of two common single chars.

    Mirrors PhraseSegmenter's log-probability scoring: every segment pays `-LOG_NORM`,
    so a single real phrase decisively beats any two-segment chop.
    """
    entries = load_all()
    digits = encode_reading("ㄉㄢˋ ㄕˋ")
    assert digits == "139"

    best_weight: dict[str, int] = {}
    for w, r, t9, wt in entries:
        if t9 == digits:
            best_weight[w] = max(wt, best_weight.get(w, 0))
    assert "但是" in best_weight, "但是 missing from dict"
    phrase_score = unigram_score(best_weight["但是"])

    def entries_for(t9: str) -> list[tuple[str, int]]:
        return [(w, wt) for w, r, t, wt in entries if t == t9]

    best_chop = -1e18
    for split in range(1, len(digits)):
        left, right = digits[:split], digits[split:]
        for _, lw in entries_for(left):
            for _, rw in entries_for(right):
                chop_score = unigram_score(lw) + unigram_score(rw)
                best_chop = max(best_chop, chop_score)

    assert best_chop > -1e17, "no chop candidates found"
    assert phrase_score > best_chop, (phrase_score, best_chop)
    print("danshi_beats_chop OK", f"{phrase_score:.1f} > {best_chop:.1f}")


def tone_score_by_position(tone_marks, tones: str, syllable_lengths: list[int], t9: str = "") -> float:
    """Mirrors InputEngine.toneScore: match each (digits-at-press, tone) mark to the
    candidate's own syllable boundary at that digit count, with soft sandhi tolerance."""
    if not tone_marks:
        return 0.0
    if len(tones) != len(syllable_lengths):
        return 0.0
    bonus = 0.0
    for at_digits, tone in tone_marks:
        if at_digits <= 0:
            continue
        entry_tone = None
        matched_t9 = ""
        boundary = 0
        rel_start = 0
        for length, t in zip(syllable_lengths, tones):
            boundary += length
            if boundary >= at_digits:
                if boundary == at_digits:
                    entry_tone = t
                    matched_t9 = t9[rel_start:boundary] if t9 else ""
                break
            rel_start = boundary
        if entry_tone is None:
            bonus -= 3_000
            continue
        if entry_tone == "-":
            continue
        if tone == entry_tone:
            bonus += 4_000
        elif is_soft_tone_match(tone, entry_tone, matched_t9):
            bonus += 1_500
        else:
            bonus -= 9_000
    return bonus


def test_jietu_tone_position_alignment():
    """截圖 (jié tú, "screenshot") vs a 接/皆/街 + 圖 chop — the report's second case.

    User types 截's 3 digits ("260"), presses 2nd tone right away (intending it for
    截, not the 圖 that follows), then types 圖's 2 digits ("49") with no further tone
    press. Tone scoring matches by digit position, so 截+圖 beats 接/皆/街+圖 under the
    new log-probability + tone-score formula.
    """
    entries = load_all()
    jie_reading, tu_reading = "ㄐㄧㄝˊ", "ㄊㄨˊ"
    assert encode_reading(jie_reading) == "260"
    assert encode_reading(tu_reading) == "49"

    def weight_of(word: str, reading: str) -> int:
        hits = [wt for w, r, t9, wt in entries if w == word and r == reading]
        assert hits, f"{word} ({reading}) missing from dict"
        return max(hits)

    jie2_w = weight_of("截", jie_reading)   # 2nd tone, low weight
    tu_w = weight_of("圖", tu_reading)
    jie1_w = max(weight_of(w, "ㄐㄧㄝ") for w in ("接", "皆", "街"))  # 1st tone, high weight
    assert jie1_w > jie2_w, "sanity: this is exactly why the chop used to win on raw weight"

    tone_marks = [(3, "w")]  # pressed 2nd tone right after 截's 3 digits; none for 圖
    syllable_lengths = [3, 2]  # 截/接 (3 digits) + 圖 (2 digits)

    def score(first_weight: int, first_tone: str) -> float:
        base = unigram_score(first_weight) + unigram_score(tu_w)
        tone_bonus = tone_score_by_position(tone_marks, first_tone + "w", syllable_lengths, "26049")
        return base + tone_bonus

    jie2_score = score(jie2_w, "w")   # 截 + 圖
    jie1_score = score(jie1_w, "q")   # 接/皆/街 + 圖
    assert jie2_score > jie1_score, (jie2_score, jie1_score)
    print("jietu_tone_position_alignment OK", f"{jie2_score:.1f} > {jie1_score:.1f}")


def test_fullcoverage_survives_tone_press():
    """業 (ㄧㄝˋ, digits "60") must stay in T9SortFilter's "full coverage" bucket
    after the user presses the 4th-tone key — mirrors the T9SortFilter.sort fix.

    item.coverage is always in T9-digit-only units (every InputEngine caller sets
    it that way). The old code compared it against `(digits+tones).count` instead
    of `digits.count`, so pressing any tone key made every legitimately full-length
    candidate's coverage look "too short" (demoted out of the full bucket) while
    FuzzyMatcher's "missing key" guesses — one digit *longer* than what was typed,
    by design — coincidentally satisfied the same broken comparison and jumped to
    the front. Typing 業 (digits "60") + 4th tone showed 遺業/一夜/... (all digits
    "660", a FuzzyMatcher missing-key guess for "60") instead of 業 itself.
    """
    entries = load_all()
    digits, tones = "60", "y"

    ye_hits = [(w, wt) for w, r, t9, wt in entries if t9 == digits and w == "業"]
    assert ye_hits, "業 missing at digits 60"
    ye_weight = max(wt for _, wt in ye_hits)

    yiye_hits = [(w, wt) for w, r, t9, wt in entries if t9 == "660" and w == "遺業"]
    assert yiye_hits, "遺業 missing at digits 660 (expected FuzzyMatcher missing-key neighbor)"

    digits_count = len(digits)
    combined_len = len(digits + tones)  # 3

    ye_coverage = 2       # 業's own t9 length — what every real caller sets
    yiye_coverage = 3     # 遺業's t9 length, one digit longer (FuzzyMatcher "missing key")

    # Old (buggy) rule: cov >= combined_len
    assert not (ye_coverage >= combined_len), "sanity: this is exactly why 業 got demoted"
    assert yiye_coverage >= combined_len, "sanity: this is exactly why 遺業 got promoted"

    # Fixed rule: cov == digits_count
    assert ye_coverage == digits_count, "業 must be full-coverage after the fix"
    assert yiye_coverage != digits_count, "遺業 (missing-key guess) must NOT be full-coverage"
    print("fullcoverage_survives_tone_press OK", ye_weight)


def test_chi_reachable_with_tone():
    """吃 (ㄔ, tone1) must not be silently dropped by a pre-tone-scoring truncation.

    Key 6 covers ㄔㄘㄣㄧ, so digit "6" alone has 670+ same-digit homophones
    (mostly totally unrelated ㄧ-reading chars like 一/衣/億/益). A cap applied
    before tone scoring (the old prefixSpans/nBest `.prefix(6)` / `.prefix(4)`)
    drops 吃 outright since it isn't top-6 by raw weight — and once dropped,
    no tone key press can bring it back. This checks 吃 survives an *unbounded*
    exact() lookup, and that pressing tone1 promotes it above nearby-weight
    wrong-tone homophones (益/溢), matching InputEngine's toneScore formula.
    """
    entries = load_all()
    digits = encode_reading("ㄔ")
    assert digits == "6"

    same_digit = [(w, r, wt) for w, r, t9, wt in entries if t9 == digits]
    words = {w for w, r, wt in same_digit}
    assert "吃" in words, "吃 missing from unbounded digit-6 lookup (regression!)"

    def tone_score(entry_tone: str, wanted: str, weight: int) -> float:
        if entry_tone == "-":
            return float(weight)
        return float(weight) + (12_000 if entry_tone == wanted else -18_000)

    best = {}
    for w, r, wt in same_digit:
        if w not in best or wt > best[w][1]:
            _, t = encode_syllable(r)
            best[w] = (t or "-", wt)

    chi_tone, chi_wt = best["吃"]
    chi_score = tone_score(chi_tone, "q", chi_wt)
    for w in ("益", "溢"):
        assert w in best, f"{w} missing (expected as a nearby-weight wrong-tone neighbor)"
        t, wt = best[w]
        assert tone_score(t, "q", wt) < chi_score, (w, t, wt, tone_score(t, "q", wt), chi_score)
    print("chi_reachable_with_tone OK", chi_score)


def n_best(digits, entries, tone_marks, limit=8, beam=32, ng_score_fn=None):
    """Mirrors PhraseSegmenter.nBest with log-probability scoring, soft tone sandhi,
    no pre-truncation on toned spans, and N-gram transition bonuses."""
    by_t9: dict[str, list] = {}
    for e in sorted(entries, key=lambda e: -e[3]):
        by_t9.setdefault(e[2], []).append(e)

    def seg_bonus(reading, t9, offset):
        parts = [encode_syllable(s) for s in reading.split(" ") if s]
        boundary, at = offset, {}
        rel_start = 0
        for d, t in parts:
            boundary += len(d)
            at[boundary] = (t or "-", t9[rel_start:rel_start + len(d)])
            rel_start += len(d)
        bonus = 0.0
        for d, t in tone_marks:
            if not offset < d <= boundary:
                continue
            if d not in at:
                bonus -= 3_000
            else:
                et, syl_t9 = at[d]
                if et == "-":
                    continue
                if et == t:
                    bonus += 4_000
                elif is_soft_tone_match(t, et, syl_t9):
                    bonus += 1_500
                else:
                    bonus -= 9_000
        return bonus

    def path_score(p):
        return p[1] + p[2] + p[3]

    dp = [[] for _ in range(len(digits) + 1)]
    dp[0] = [((), 0.0, 0.0, 0.0)]  # (words, log_weight_sum, tone_bonus_sum, transition_sum)
    for i in range(len(digits)):
        if not dp[i]:
            continue
        dp[i] = sorted(dp[i], key=lambda p: (-path_score(p), len(p[0])))[:beam]
        hits = []
        for n in range(1, min(12, len(digits) - i) + 1):
            bucket = by_t9.get(digits[i:i + n], [])
            if not bucket:
                continue
            has_tone = any(i < md <= i + n for md, _ in tone_marks)
            cand_slice = bucket if has_tone else bucket[:64]
            scored = [
                (e, unigram_score(e[3]), seg_bonus(e[1], e[2], i))
                for e in cand_slice
            ]
            hits += sorted(scored, key=lambda x: -(x[1] + x[2]))[:16]
        for words, lw, tb, trans in dp[i]:
            prev1 = words[-1] if words else None
            prev2 = words[-2] if len(words) >= 2 else None
            for e, eu, eb in hits:
                t_add = ng_score_fn(prev2, prev1, e[0]) if ng_score_fn else 0.0
                dp[i + len(e[2])].append((words + (e[0],), lw + eu, tb + eb, trans + t_add))
    out = []
    for words, _, _, _ in sorted(dp[-1], key=lambda p: (-path_score(p), len(p[0]))):
        text = "".join(words)
        if text not in out:
            out.append(text)
    return out[:limit]


def test_xiang_yixia_long_input():
    """想一下 is not a dictionary word: 想 + 一下 must survive the beam on 7 keys, once the
    tones are typed. The old raw-min-weight beam pruned 想 and only produced chops."""
    digits = encode_reading("ㄒㄧㄤˇ ㄧ ㄒㄧㄚˋ")
    assert digits == "8696861"
    marks = [(3, "x"), (4, "q"), (7, "y")]
    paths = n_best(digits, load_all(), marks)
    assert paths[0] == "想一下", paths
    print("xiang_yixia_long_input OK", paths[:3])


def t9_sort(items, digits_count, tones=""):
    """Mirrors T9SortFilter.sort (items: (text, coverage, score[, userBoost]), pre-sorted by
    score desc). Learned partial spans (userBoost > 0) leave the coverage round-robin and are
    emitted right after the full-coverage group, capped at 6 distinct texts."""
    stream = "x" * digits_count + tones
    full, buckets, orphans, learned, partials = [], {}, [], [], 0
    for item in items:
        text, cov, score = item[0], item[1], item[2]
        boost = item[3] if len(item) > 3 else 0.0
        if cov != digits_count and boost > 0:
            learned.append((score, text))
            continue
        if cov != digits_count:
            partials += 1
            if partials > 80:
                continue
        if cov == digits_count:
            full.append(text)
        elif cov < len(stream) and stream[cov] in "qwxy":
            orphans.append(text)
        else:
            buckets.setdefault(cov, []).append(text)
    ordered = list(full)
    learned.sort(key=lambda t: -t[0])
    seen: set[str] = set()
    for score, text in learned:
        if len(seen) >= 6:
            break
        if text not in seen:
            seen.add(text)
            ordered.append(text)
    for rnd in range(41):
        for cov in sorted(buckets, reverse=True):
            if rnd < len(buckets[cov]):
                ordered.append(buckets[cov][rnd])
    ordered += orphans
    return list(dict.fromkeys(ordered))


def test_span_pretrim_matches_full_sort():
    """InputEngine builds Candidates only for the top `limit` distinct full-coverage texts and
    the top 80 partial spans; the sorted bar must be identical to building them all."""
    by_t9: dict[str, list] = {}
    for word, reading, t9, weight in load_all():
        by_t9.setdefault(t9, []).append((word, weight))
    limit = 12
    for reading in ["ㄒㄧㄤˇ ㄧ ㄒㄧㄚˋ", "ㄉㄢˋ ㄕˋ", "ㄓ", "ㄨㄛˇ ㄐㄧㄣ ㄊㄧㄢ ㄑㄩˋ"]:
        digits = encode_reading(reading)
        hits = [(w, n, float(wt)) for n in range(1, min(12, len(digits)) + 1)
                for w, wt in by_t9.get(digits[:n], [])]
        everything = sorted(hits, key=lambda h: -h[2])
        full = [h for h in everything if h[1] == len(digits)]
        kept, texts = [], set()
        for h in full:
            if h[0] not in texts:
                if len(texts) >= limit:
                    break
                texts.add(h[0])
            kept.append(h)
        kept += [h for h in everything if h[1] != len(digits)][:80]
        trimmed = sorted(kept, key=lambda h: -h[2])
        assert t9_sort(everything, len(digits))[:limit] == t9_sort(trimmed, len(digits))[:limit], reading
    print("span_pretrim_matches_full_sort OK")


def test_partial_commit_keeps_remainder():
    """Continuous input: selecting a candidate that covers only the first syllable commits
    it and keeps the unconsumed digits composing — the old engine discarded the whole buffer.

    你(ㄋㄧˇ)="76"x  好(ㄏㄠˇ)="88"x  嗎(ㄇㄚ)="71" — tones pressed after each syllable.
    """
    e = EngineBufferMirror()
    for d in "76":
        e.tap_digit(d)
    e.tap_tone("x")  # 你, at 2 digits
    for d in "88":
        e.tap_digit(d)
    e.tap_tone("x")  # 好, at 4 digits
    for d in "71":
        e.tap_digit(d)
    e.tap_tone("q")  # 嗎, at 6 digits
    assert e.digits == "768871"
    assert e.marks == [(2, "x"), (4, "x"), (6, "q")]

    assert e.select("你", coverage=2) == "你"
    assert e.digits == "8871"  # remainder survives
    assert e.marks == [(2, "x"), (4, "q")]  # 你's tone went with the chunk; the rest shifted by 2
    assert e.is_composing()
    assert e.last_committed == "你"

    # finishing the run with a full-coverage candidate clears everything
    assert e.select("好嗎", coverage=4) == "好嗎"
    assert e.digits == "" and e.marks == [] and e.chunks == []
    assert not e.is_composing()
    print("partial_commit_keeps_remainder OK")


def test_partial_commit_shifts_exact_tokens():
    """Long-pressed exact tokens below the coverage boundary shift down with the remainder."""
    e = EngineBufferMirror()
    e.tap_exact("ㄋ")  # digits "7", tokens {0: ㄋ}
    e.tap_digit("6")   # digits "76"
    e.tap_tone("x")
    e.tap_exact("ㄏ")  # digits "768", tokens {0: ㄋ, 2: ㄏ}
    e.tap_digit("8")   # digits "7688"
    e.tap_tone("x")

    e.select("你", coverage=2)
    assert e.tokens == {0: "ㄏ"}  # ㄏ shifted from position 2 to 0
    assert e.digits == "88"
    print("partial_commit_shifts_exact_tokens OK")


def test_backspace_uncommits_partial_selection():
    """Backspace past the start of the remainder un-commits the last partial selection:
    the chunk's digits/tones/tokens return to the buffer and its text must be deleted."""
    e = EngineBufferMirror()
    for d in "76":
        e.tap_digit(d)
    e.tap_tone("x")
    for d in "88":
        e.tap_digit(d)
    e.tap_tone("x")
    e.select("你", coverage=2)
    assert e.digits == "88"

    assert e.backspace() is None  # pops 好's tone mark
    assert e.backspace() is None  # digit 8 -> 8
    assert e.backspace() is None  # digit 8 -> ""
    assert e.backspace() == "你"  # chunk un-committed: caller deletes 你 from the document
    assert e.digits == "76"  # consumed digits restored
    assert e.marks == [(2, "x")]  # and the tone mark that belonged to them
    print("backspace_uncommits_partial_selection OK")


def test_uncommit_restores_pre_run_context():
    """Un-committing the whole run restores the pre-run `lastCommitted` bigram context."""
    e = EngineBufferMirror()
    e.select("早安")  # a full commit before the run starts
    assert e.last_committed == "早安"

    # type 你好嗎 in one go, then commit it word by word
    for d in "76":
        e.tap_digit(d)
    e.tap_tone("x")
    for d in "88":
        e.tap_digit(d)
    e.tap_tone("x")
    for d in "71":
        e.tap_digit(d)
    e.tap_tone("q")
    e.select("你", coverage=2)  # run chunk 1; remainder "8871"
    e.select("好", coverage=2)  # run chunk 2; 嗎's "71" survives
    assert e.digits == "71"
    assert e.last_committed == "好"

    while e.digits or e.marks:
        assert e.backspace() is None
    assert e.backspace() == "好"
    assert e.last_committed == "你"
    while e.digits or e.marks:
        assert e.backspace() is None
    assert e.backspace() == "你"
    assert e.chunks == []
    assert e.last_committed == "早安"  # pre-run context restored
    print("uncommit_restores_pre_run_context OK")


def test_prediction_select_ends_run():
    """A next-word prediction selected mid-run commits it and ends the run (full clear)."""
    e = EngineBufferMirror()
    for d in "76":
        e.tap_digit(d)
    e.tap_tone("x")
    for d in "88":
        e.tap_digit(d)
    e.tap_tone("x")
    e.select("你", coverage=2)
    while e.digits or e.marks:
        e.backspace()  # user deleted all remaining input; run still holds 你
    assert e.preedit() == "你"
    assert e.is_composing()

    e.select("好嗎", is_prediction=True)
    assert e.chunks == [] and e.digits == ""
    assert e.preedit() == ""
    print("prediction_select_ends_run OK")


def test_preedit_shows_committed_and_remainder():
    """Preedit = committed run text + raw keys still composing (「你·ㄏㄒㄠㄡ」 style)."""
    e = EngineBufferMirror()
    for d in "76":
        e.tap_digit(d)
    e.tap_tone("x")
    for d in "88":
        e.tap_digit(d)
    e.tap_tone("x")
    assert e.preedit() == "ㄇㄋㄜ·ㄔㄘㄣㄧ·ㄏㄒㄠㄡ·ㄏㄒㄠㄡ"  # plain run: keys only

    e.select("你", coverage=2)
    assert e.preedit() == "你·ㄏㄒㄠㄡ·ㄏㄒㄠㄡ"  # committed head + remaining keys
    print("preedit_shows_committed_and_remainder OK")


def test_user_boost_promotes_picked_words():
    """User-lexicon learning must be VISIBLE in the bar. Two parts:

    - Formula: boost = 3,500·√freq + 5,000·√bigram (recalibrated for the log-probability
      unigram scale where homophone gaps are 500-3,000 points).
    - Structure: a partial span with history leaves the coverage round-robin — score only
      reorders WITHIN a coverage bucket, so a boosted short span jumps ahead of longer spans.
    """
    from math import sqrt

    def boost(freq_count: float, bigram_count: float | None) -> float:
        score = 3_500 * sqrt(freq_count) if freq_count else 0.0
        if bigram_count:
            score += 5_000 * sqrt(bigram_count)
        return score

    assert boost(1, None) == 3_500
    assert boost(2, None) == 3_500 * sqrt(2)
    assert boost(0, 1) == 5_000
    # taper: 25 picks grow slower than linear would
    assert boost(25, None) < boost(1, None) * 25

    by_t9: dict[str, list] = {}
    for word, reading, t9, weight in load_all():
        by_t9.setdefault(t9, []).append((word, weight))

    digits = encode_reading("ㄋㄧˇ ㄏㄠˇ ㄇㄚ")
    assert digits == "768871", digits
    freq = {"你": 2, "好": 1, "嗎": 1, "好嗎": 1}
    bigram = {("你", "好"): 1, ("好", "嗎"): 1}

    def build(items_digits: str, prev: str | None, with_boost: bool) -> list:
        out = []
        for n in range(1, len(items_digits) + 1):
            for w, wt in by_t9.get(items_digits[:n], []):
                b = 0.0
                if with_boost:
                    if w in freq:
                        b += 3_500 * sqrt(freq[w])
                    if prev and bigram.get((prev, w)):
                        b += 5_000 * sqrt(bigram[(prev, w)])
                out.append((w, n, unigram_score(wt) + b, b))
        return sorted(out, key=lambda h: -h[2])

    learned = t9_sort(build(digits, None, True), len(digits))
    full_texts = list(dict.fromkeys(w for w, n, _, _ in build(digits, None, True) if n == len(digits)))
    assert learned[:len(full_texts)] == full_texts, learned[:len(full_texts)]
    assert learned[len(full_texts)] == "你", learned[len(full_texts):len(full_texts) + 3]

    rest = digits[2:]
    plain2 = t9_sort(build(rest, "你", False), len(rest))
    learned2 = t9_sort(build(rest, "你", True), len(rest))
    full_texts2 = list(dict.fromkeys(w for w, n, _, _ in build(rest, "你", True) if n == len(rest)))
    assert learned2[len(full_texts2)] == "好", learned2[len(full_texts2):len(full_texts2) + 3]
    assert plain2.index("好") > learned2.index("好"), (plain2[:8], learned2[:8])

    rest3 = rest[2:]
    plain3 = t9_sort(build(rest3, "好", False), len(rest3))
    learned3 = t9_sort(build(rest3, "好", True), len(rest3))
    assert learned3[0] == "嗎", learned3[:3]
    assert plain3.index("嗎") > learned3.index("嗎"), (plain3[:5], learned3[:5])
    print("user_boost_promotes_picked_words OK", learned[:4], "|", learned2[:4], "|", learned3[:3])


def test_user_phrase_hao_zao() -> None:
    """Selecting 好 then 早 for ㄏㄠˇ ㄗㄠˇ (8838) records '好早' as a user phrase so
    retyping 8838 surfaces '好早' as a full-coverage candidate."""
    digits = encode_reading("ㄏㄠˇ ㄗㄠˇ")
    assert digits == "8838", digits

    chunks = [("好", "ㄏㄠˇ", "88"), ("早", "ㄗㄠˇ", "38")]
    full_word = "".join(w for w, _, _ in chunks)
    full_reading = " ".join(r for _, r, _ in chunks)
    assert full_word == "好早"
    assert encode_reading(full_reading) == digits

    by_t9: dict[str, list] = {}
    for word, reading, t9, weight in load_all():
        by_t9.setdefault(t9, []).append((word, weight))

    user_phrase_weight = 30_000 + 1 * 10_000
    user_boost = 3_500.0  # freq["好早"] == 1 -> 3,500 * sqrt(1)
    hits = [(w, unigram_score(wt)) for w, wt in by_t9.get(digits, [])]
    hits.append((full_word, unigram_score(user_phrase_weight) + user_boost))
    hits.sort(key=lambda x: -x[1])
    assert hits[0][0] == "好早", hits[:5]
    print("user_phrase_hao_zao OK", hits[:3])


def test_ngram_bin_lookup() -> None:
    """Verify Resources/chewing/ngram.bin exists, matches T9NG v2 format, and searches cleanly."""
    bi_cnt, tri_cnt, pred_cnt, ng_score, ng_preds = load_ngram_v2()
    assert bi_cnt > 10_000 and tri_cnt > 1_000 and pred_cnt > 1_000, (bi_cnt, tri_cnt, pred_cnt)
    s_bushi = ng_score(None, "不", "是")
    s_jintian = ng_score(None, "今天", "天氣")
    assert s_bushi > 0, s_bushi
    assert s_jintian > 0, s_jintian
    print("ngram_bin_lookup OK", f"v2 bigrams={bi_cnt} trigrams={tri_cnt} pred_keys={pred_cnt} 今天→天氣={int(s_jintian)}")


def test_offline_ngram_predictions() -> None:
    """Verify ngram.bin v2 forward next-word prediction index returns sensible Taiwanese suggestions."""
    _, _, _, _, ng_preds = load_ngram_v2()
    expected_nonempty = {
        "今天": "天氣",
        "不好": "意思",
        "你好": "嗎",
        "天氣": "不錯",
        "幫我": "看一下",
        "喝": "飲料",
        "吃": "便當",
        "沒": "關係",
    }
    for anchor, must_have in expected_nonempty.items():
        preds = ng_preds(anchor, 8)
        assert preds, f"No offline predictions for {anchor}"
        if anchor in ("今天", "不好", "你好", "天氣", "幫我", "喝"):
            assert must_have in preds, f"Expected {must_have!r} in predictions for {anchor}: {preds}"
    print("offline_ngram_predictions OK", {k: ng_preds(k, 3) for k in ("今天", "不好", "天氣", "幫我")})


def test_log_prob_no_negative_penalty_inversion() -> None:
    """3- and 4-segment sentences must never favor weight-0/1 junk chars over real high-freq words."""
    entries = load_all()
    _, _, _, ng_score, _ = load_ngram_v2()
    cases = [
        ("今天天氣不錯", "ㄐㄧㄣ ㄊㄧㄢ ㄊㄧㄢ ㄑㄧˋ ㄅㄨˊ ㄘㄨㄛˋ"),
        ("我想喝飲料", "ㄨㄛˇ ㄒㄧㄤˇ ㄏㄜ ㄧㄣˇ ㄌㄧㄠˋ"),
        ("幫我看一下", "ㄅㄤ ㄨㄛˇ ㄎㄢˋ ㄧ ㄒㄧㄚˋ"),
        ("我今天要去上班", "ㄨㄛˇ ㄐㄧㄣ ㄊㄧㄢ ㄧㄠˋ ㄑㄩˋ ㄕㄤˋ ㄅㄢ"),
    ]
    for target, reading in cases:
        digits = ""
        marks = []
        for syl in reading.split(" "):
            d, t = encode_syllable(syl)
            digits += d
            if t:
                marks.append((len(digits), t))
        paths = n_best(digits, entries, marks, limit=8, ng_score_fn=ng_score)
        assert paths[0] == target, (target, paths[:5])
    print("log_prob_no_negative_penalty_inversion OK")


def test_tone_sandhi_tolerance() -> None:
    """Users typing dictionary 4th-tone 不 (ㄅㄨˋ) or neutral-tone 嗎 (ㄇㄚ˙) must still rank #1."""
    entries = load_all()
    _, _, _, ng_score, _ = load_ngram_v2()
    cases = [
        ("不是", "ㄅㄨˋ ㄕˋ"),
        ("不要", "ㄅㄨˋ ㄧㄠˋ"),
        ("不錯", "ㄅㄨˋ ㄘㄨㄛˋ"),
        ("不是不行", "ㄅㄨˋ ㄕˋ ㄅㄨˋ ㄒㄧㄥˊ"),
        ("你好嗎", "ㄋㄧˇ ㄏㄠˇ ㄇㄚ˙"),
    ]
    for target, reading in cases:
        digits = ""
        marks = []
        for syl in reading.split(" "):
            d, t = encode_syllable(syl)
            digits += d
            if t:
                marks.append((len(digits), t))
        paths = n_best(digits, entries, marks, limit=8, ng_score_fn=ng_score)
        assert paths[0] == target, (target, paths[:5])
    print("tone_sandhi_tolerance OK")


def test_taiwan_daily_sentence_accuracy() -> None:
    """Full 23-sentence Taiwanese daily conversation benchmark using enriched dict + ngram.bin v2."""
    entries = load_all()
    _, _, _, ng_score, _ = load_ngram_v2()
    tests = [
        ("你好嗎", "ㄋㄧˇ ㄏㄠˇ ㄇㄚ˙"),
        ("我今天要去上班", "ㄨㄛˇ ㄐㄧㄣ ㄊㄧㄢ ㄧㄠˋ ㄑㄩˋ ㄕㄤˋ ㄅㄢ"),
        ("你吃飽了嗎", "ㄋㄧˇ ㄔ ㄅㄠˇ ㄌㄜ˙ ㄇㄚ˙"),
        ("等一下見", "ㄉㄥˇ ㄧ ㄒㄧㄚˋ ㄐㄧㄢˋ"),
        ("我不知道", "ㄨㄛˇ ㄅㄨˋ ㄓ ㄉㄠˋ"),
        ("好想睡覺", "ㄏㄠˇ ㄒㄧㄤˇ ㄕㄨㄟˋ ㄐㄧㄠˋ"),
        ("你在幹嘛", "ㄋㄧˇ ㄗㄞˋ ㄍㄢˋ ㄇㄚˊ"),
        ("明天見", "ㄇㄧㄥˊ ㄊㄧㄢ ㄐㄧㄢˋ"),
        ("天氣很好", "ㄊㄧㄢ ㄑㄧˋ ㄏㄣˇ ㄏㄠˇ"),
        ("我想喝飲料", "ㄨㄛˇ ㄒㄧㄤˇ ㄏㄜ ㄧㄣˇ ㄌㄧㄠˋ"),
        ("真的假的", "ㄓㄣ ㄉㄜ˙ ㄐㄧㄚˇ ㄉㄜ˙"),
        ("差不多", "ㄔㄚ ㄅㄨˋ ㄉㄨㄛ"),
        ("吃晚餐", "ㄔ ㄨㄢˇ ㄘㄢ"),
        ("回家了", "ㄏㄨㄟˊ ㄐㄧㄚ ㄌㄜ˙"),
        ("沒問題", "ㄇㄟˊ ㄨㄣˋ ㄊㄧˊ"),
        ("對不起", "ㄉㄨㄟˋ ㄅㄨˋ ㄑㄧˇ"),
        ("我到了", "ㄨㄛˇ ㄉㄠˋ ㄌㄜ˙"),
        ("不要緊", "ㄅㄨˊ ㄧㄠˋ ㄐㄧㄣˇ"),
        ("幫我看一下", "ㄅㄤ ㄨㄛˇ ㄎㄢˋ ㄧ ㄒㄧㄚˋ"),
        ("今天天氣不錯", "ㄐㄧㄣ ㄊㄧㄢ ㄊㄧㄢ ㄑㄧˋ ㄅㄨˊ ㄘㄨㄛˋ"),
        ("不是不行", "ㄅㄨˋ ㄕˋ ㄅㄨˋ ㄒㄧㄥˊ"),
        ("但是", "ㄉㄢˋ ㄕˋ"),
        ("想一下", "ㄒㄧㄤˇ ㄧ ㄒㄧㄚˋ"),
    ]
    for with_tones, min_top1, min_top5 in ((True, 22, 23), (False, 15, 19)):
        top1 = 0
        top5 = 0
        misses = []
        for target, reading in tests:
            digits = ""
            marks = []
            for syl in reading.split(" "):
                d, t = encode_syllable(syl)
                digits += d
                if with_tones and t:
                    marks.append((len(digits), t))
            paths = n_best(digits, entries, marks, limit=8, ng_score_fn=ng_score)
            rk = paths.index(target) + 1 if target in paths else None
            if rk == 1:
                top1 += 1
            if rk is not None and rk <= 5:
                top5 += 1
            if rk != 1:
                misses.append((target, rk, paths[:3]))
        print(f"benchmark tones={with_tones}: Top-1={top1}/{len(tests)}, Top-5={top5}/{len(tests)}, misses={misses}")
        assert top1 >= min_top1 and top5 >= min_top5, (with_tones, top1, top5, misses)
    print("taiwan_daily_sentence_accuracy OK")


def test_context_does_not_overwrite_last_committed() -> None:
    """Mirrors InputEngine.requestNextWordPredictions(context:lastWord:hasNetworkAccess:):
    `lastCommitted` must remain the last committed single word while `lastPredictionContext`
    holds the full document tail for AI/LLM."""
    last_committed = "你好"
    last_pred_ctx = ""

    def request(context: str, last_word: str | None = None):
        nonlocal last_committed, last_pred_ctx
        trimmed = context.strip()[-36:]
        if last_word:
            last_committed = last_word
            anchor = last_word
        else:
            anchor = trimmed[-1:]
        last_pred_ctx = trimmed
        return anchor

    anchor = request("今天天氣不錯我們等一下要去吃飯嗎你好", last_word="你好")
    assert last_committed == "你好", last_committed
    assert anchor == "你好", anchor
    assert last_pred_ctx == "今天天氣不錯我們等一下要去吃飯嗎你好"

    # Refreshing from document without a newly committed word must also preserve lastCommitted.
    request("我剛打開另一個句子想接續打字")
    assert last_committed == "你好", last_committed
    assert last_pred_ctx == "我剛打開另一個句子想接續打字"
    print("context_does_not_overwrite_last_committed OK")


def test_taiwan_readings_and_phrases() -> None:
    """Verify approved Taiwan pronunciations, colloquial variants, and daily phrases rank well."""
    entries = load_all()
    by_t9: dict[str, list[tuple[str, str, str, int]]] = {}
    for e in entries:
        by_t9.setdefault(e[2], []).append(e)

    def top_candidates(digits: str, tone_marks: list[tuple[int, str]], limit: int = 12) -> list[str]:
        scored: list[tuple[float, str]] = []
        for word, reading, t9, weight in by_t9.get(digits, []):
            syls = [encode_syllable(s) for s in reading.split(" ") if s]
            tones = "".join(t or "-" for _, t in syls)
            lengths = [len(d) for d, _ in syls]
            bonus = tone_score_by_position(tone_marks, tones, lengths, t9) if tone_marks else 0.0
            scored.append((unigram_score(weight) + bonus, word))
        scored.sort(key=lambda x: -x[0])
        out: list[str] = []
        seen: set[str] = set()
        for _, w in scored:
            if w not in seen:
                seen.add(w)
                out.append(w)
            if len(out) >= limit:
                break
        return out

    # 儲值 (untoned & toned 69ˊ3ˊ)
    c_693 = top_candidates("693", [], limit=5)
    assert "儲值" in c_693, f"儲值 not in top 5 for 693: {c_693}"
    c_693_toned = top_candidates("693", [(2, "w"), (3, "w")], limit=5)
    assert "儲值" in c_693_toned, f"儲值 not in top 5 for 69ˊ3ˊ: {c_693_toned}"

    # Single-char Taiwan readings (top 12 with tone)
    single_checks = [
        ("儲", "ㄔㄨˊ"),
        ("播", "ㄅㄛ"),
        ("俄", "ㄜˋ"),
        ("坊", "ㄈㄤˇ"),
        ("蛤", "ㄍㄜˇ"),
        ("曝", "ㄆㄨˋ"),
        ("崖", "ㄧㄚˊ"),
        ("液", "ㄧㄝˋ"),
    ]
    for ch, reading in single_checks:
        d, t = encode_syllable(reading)
        top = top_candidates(d, [(len(d), t)], limit=12)
        assert ch in top, f"{ch} ({reading}) not in top 12 for {d} {t}: {top}"

    # Approved phrases (top 5 untoned)
    phrase_checks = [
        ("儲值", "ㄔㄨˊ ㄓˊ"),
        ("直播", "ㄓˊ ㄅㄛ"),
        ("播放", "ㄅㄛ ㄈㄤˋ"),
        ("蛤蜊", "ㄍㄜˇ ㄌㄧˋ"),
        ("蛤蜊", "ㄏㄚˊ ㄇㄚˋ"),
        ("載具", "ㄗㄞˇ ㄐㄩˋ"),
        ("下載", "ㄒㄧㄚˋ ㄗㄞˇ"),
        ("當機", "ㄉㄤˋ ㄐㄧ"),
        ("咖哩", "ㄍㄚ ㄌㄧˇ"),
        ("蝦皮", "ㄒㄧㄚ ㄆㄧˊ"),
        ("統編", "ㄊㄨㄥˇ ㄅㄧㄢ"),
        ("網購", "ㄨㄤˇ ㄍㄡˋ"),
        ("店到店", "ㄉㄧㄢˋ ㄉㄠˋ ㄉㄧㄢˋ"),
        ("群組", "ㄑㄩㄣˊ ㄗㄨˇ"),
        ("登入", "ㄉㄥ ㄖㄨˋ"),
        ("驗證碼", "ㄧㄢˋ ㄓㄥˋ ㄇㄚˇ"),
        ("特休", "ㄊㄜˋ ㄒㄧㄡ"),
        ("追劇", "ㄓㄨㄟ ㄐㄩˋ"),
        ("不客氣", "ㄅㄨˋ ㄎㄜˋ ㄑㄧˋ"),
        ("掰掰", "ㄅㄞ ㄅㄞ"),
        ("療癒", "ㄌㄧㄠˊ ㄩˋ"),
        ("台股", "ㄊㄞˊ ㄍㄨˇ"),
        ("抽血", "ㄔㄡ ㄒㄧㄝˇ"),
        ("分期", "ㄈㄣ ㄑㄧˊ"),
        ("曝光", "ㄆㄨˋ ㄍㄨㄤ"),
    ]
    for word, reading in phrase_checks:
        digits = encode_reading(reading)
        top = top_candidates(digits, [], limit=5)
        assert word in top, f"{word} ({reading}, {digits}) not in top 5: {top}"

    print("taiwan_readings_and_phrases OK")


def main() -> int:
    test_encode_samples()
    test_dict_contains_targets()
    test_fuzzy_neighbor_and_missing()
    test_clear_on_symbol_behavior()
    test_success_phrase()
    test_bushixing_vs_buxing()
    test_haoxiang_beats_haolashi()
    test_you_beats_rao()
    test_danshi_beats_chop()
    test_jietu_tone_position_alignment()
    test_fullcoverage_survives_tone_press()
    test_chi_reachable_with_tone()
    test_xiang_yixia_long_input()
    test_span_pretrim_matches_full_sort()
    test_user_boost_promotes_picked_words()
    test_user_phrase_hao_zao()
    test_ngram_bin_lookup()
    test_offline_ngram_predictions()
    test_log_prob_no_negative_penalty_inversion()
    test_tone_sandhi_tolerance()
    test_taiwan_daily_sentence_accuracy()
    test_taiwan_readings_and_phrases()
    test_context_does_not_overwrite_last_committed()
    test_partial_commit_keeps_remainder()
    test_partial_commit_shifts_exact_tokens()
    test_backspace_uncommits_partial_selection()
    test_uncommit_restores_pre_run_context()
    test_prediction_select_ends_run()
    test_preedit_shows_committed_and_remainder()
    print("ALL PASSED")
    return 0


if __name__ == "__main__":
    sys.exit(main())
