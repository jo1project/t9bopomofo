#!/usr/bin/env python3
"""Collect weekly Taiwan trending hotword candidates and update site/data/hotwords_tw.json.

Fetches ONLY Taiwan-relevant public feeds:
  - Google Trends TW RSS (geo=TW)
  - PTT hot board titles (Gossiping, C_Chat, Baseball, Stock)

Every candidate is checked against chewing_base.dict.yaml and taiwan_phrases.dict.yaml
to avoid duplicating existing words, annotated with Taiwan Bopomofo readings, and flagged
with `needs_review` whenever a character has multiple common readings or is missing.
Designed to open a Pull Request for human review (NEVER auto-merge).
"""

from __future__ import annotations

import argparse
import datetime as dt
import html
import json
import re
import sys
import urllib.error
import urllib.request
import xml.etree.ElementTree as ET
from collections import Counter
from pathlib import Path
from typing import Dict, List, Optional, Set, Tuple

ROOT = Path(__file__).resolve().parents[1]
CHEWING_BASE = ROOT / "Resources" / "chewing" / "chewing_base.dict.yaml"
TAIWAN_DICT = ROOT / "Resources" / "chewing" / "taiwan_phrases.dict.yaml"
DEFAULT_OUTPUT = ROOT / "site" / "data" / "hotwords_tw.json"

MAX_BYTES = 512 * 1024
MAX_ENTRIES = 2_000
MIN_WEIGHT = 100
MAX_WEIGHT = 12_000

GOOGLE_TRENDS_TW_RSS = "https://trends.google.com/trending/rss?geo=TW"
PTT_BOARDS = ("Gossiping", "C_Chat", "Baseball", "Stock")
USER_AGENT = "T9Bopomofo-HotwordsBot/1.0 (+https://t9.my1st123.pp.ua)"

CJK_RUN_RE = re.compile(r"[\u4e00-\u9fff]{2,}")
PTT_TITLE_RE = re.compile(r'<div class="title">.*?<a [^>]+>(.*?)</a>', re.S)
TAG_PREFIX_RE = re.compile(r"^\[[^\]]+\]\s*|^Re:\s*|^Fw:\s*", re.I)

STOPWORDS = {
    "新聞", "問卦", "討論", "閒聊", "情報", "公告", "心得", "分享", "問題", "請問",
    "求助", "發問", "請益", "爆卦", "轉錄", "今天", "昨天", "明天", "現在", "大家",
    "有人", "這樣", "那個", "這個", "什麼", "怎麼", "為什麼", "不是", "沒有", "可以",
    "覺得", "還是", "真的", "其實", "感覺", "時候", "地方", "台灣", "中國", "日本",
    "美國", "韓國", "台北", "新北", "台中", "高雄", "網友", "表示", "報導", "最新",
    "一個", "兩個", "自己", "我們", "他們", "你們", "她們", "因為", "所以", "但是",
    "不過", "雖然", "如果", "已經", "應該", "知道", "喜歡", "看到", "聽到", "覺得",
}


def load_dict_tables(
    base_path: Path = CHEWING_BASE,
    tw_path: Path = TAIWAN_DICT,
) -> Tuple[Dict[str, List[Tuple[str, int]]], Set[str]]:
    """Return (char_readings_sorted_desc, known_high_weight_words)."""
    char_map: Dict[str, Dict[str, int]] = {}
    known_words: Set[str] = set()

    # Load base first, then Taiwan overrides (higher priority).
    for path, is_tw in ((base_path, False), (tw_path, True)):
        if not path.exists():
            continue
        past = False
        for line in path.read_text(encoding="utf-8").splitlines():
            s = line.strip()
            if not past:
                if s == "...":
                    past = True
                continue
            if not s or s.startswith("#"):
                continue
            cols = line.split("\t")
            if len(cols) < 2:
                continue
            word = cols[0].strip()
            reading = cols[1].strip()
            try:
                weight = int(cols[2].strip()) if len(cols) >= 3 else 0
            except ValueError:
                weight = 0

            if len(word) == 1 and "\u4e00" <= word <= "\u9fff":
                effective_wt = weight + (50_000 if is_tw else 0)
                prev = char_map.get(word, {}).get(reading, -1)
                if effective_wt > prev:
                    char_map.setdefault(word, {})[reading] = effective_wt
            elif len(word) >= 2:
                if is_tw or weight >= 500:
                    known_words.add(word)

    sorted_chars: Dict[str, List[Tuple[str, int]]] = {
        ch: sorted(rd_dict.items(), key=lambda kv: -kv[1])
        for ch, rd_dict in char_map.items()
    }
    return sorted_chars, known_words


def annotate_word(
    word: str,
    char_readings: Dict[str, List[Tuple[str, int]]],
) -> Tuple[Optional[str], bool, List[str]]:
    """Annotate a CJK word with Taiwan Bopomofo.

    Returns (reading_or_None, needs_review, notes).
    """
    syls: List[str] = []
    notes: List[str] = []
    needs_review = False
    for ch in word:
        options = char_readings.get(ch)
        if not options:
            return None, True, [f"{ch}: 查無注音"]
        best_rd, best_wt = options[0]
        syls.append(best_rd)
        if len(options) >= 2:
            second_rd, second_wt = options[1]
            # Flag polyphones when the alternate reading is reasonably common or TW-boosted.
            if second_wt >= 500 and best_wt < 50_000 and second_wt * 5 >= best_wt:
                needs_review = True
                notes.append(f"{ch}:{best_rd}/{second_rd}")
    return " ".join(syls), needs_review, notes


def extract_candidates(
    titles: List[str],
    existing_words: Set[str],
    min_count: int = 2,
    max_new: int = 30,
) -> List[Tuple[str, int]]:
    """Extract recurring 2-5 char Traditional CJK n-gram candidates not already in dictionaries."""
    counts: Counter[str] = Counter()
    for raw_title in titles:
        cleaned = TAG_PREFIX_RE.sub("", html.unescape(raw_title).strip())
        if not cleaned:
            continue
        seen_in_title: Set[str] = set()
        for run in CJK_RUN_RE.findall(cleaned):
            max_n = min(4, len(run))
            pieces = [run[i : i + n] for n in range(2, max_n + 1) for i in range(len(run) - n + 1)]
            for piece in pieces:
                if piece in STOPWORDS or piece in existing_words or piece in seen_in_title:
                    continue
                if len(set(piece)) == 1:
                    continue
                seen_in_title.add(piece)
                counts[piece] += 1

    ranked = [
        (word, cnt)
        for word, cnt in counts.most_common()
        if cnt >= min_count
    ]
    return ranked[:max_new]


def fetch_url(url: str, headers: Optional[Dict[str, str]] = None, timeout: int = 10) -> str:
    req_headers = {"User-Agent": USER_AGENT}
    if headers:
        req_headers.update(headers)
    req = urllib.request.Request(url, headers=req_headers)
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return resp.read().decode("utf-8", errors="ignore")


def fetch_google_trends_tw() -> List[str]:
    xml_text = fetch_url(GOOGLE_TRENDS_TW_RSS)
    root = ET.fromstring(xml_text)
    titles: List[str] = []
    for item in root.findall(".//item/title"):
        if item.text and item.text.strip():
            # Repeat high-signal Trends items twice so unique keywords clear min_count=2.
            titles.append(item.text.strip())
            titles.append(item.text.strip())
    return titles


def fetch_ptt_board(board: str) -> List[str]:
    url = f"https://www.ptt.cc/bbs/{board}/index.html"
    body = fetch_url(url, headers={"Cookie": "over18=1"})
    return [html.unescape(m.strip()) for m in PTT_TITLE_RE.findall(body) if m.strip()]


def validate_pack(pack: dict) -> None:
    if pack.get("schemaVersion") != 1:
        raise ValueError(f"Unsupported schemaVersion: {pack.get('schemaVersion')}")
    entries = pack.get("entries")
    if not isinstance(entries, list) or not entries:
        raise ValueError("entries must be a non-empty list")
    if len(entries) > MAX_ENTRIES:
        raise ValueError(f"Too many entries: {len(entries)} > {MAX_ENTRIES}")
    seen: Set[Tuple[str, str]] = set()
    for item in entries:
        w = item["w"]
        r = item["r"]
        p = item["p"]
        if not isinstance(w, str) or not w or len(w) > 12:
            raise ValueError(f"Invalid word: {w!r}")
        if not isinstance(r, str) or not r:
            raise ValueError(f"Invalid reading for {w!r}: {r!r}")
        if len(r.split(" ")) != len(w):
            raise ValueError(f"Syllable mismatch: {w!r} vs {r!r}")
        if not isinstance(p, int) or not (MIN_WEIGHT <= p <= MAX_WEIGHT):
            raise ValueError(f"Weight out of range for {w!r}: {p!r}")
        key = (w, r)
        if key in seen:
            raise ValueError(f"Duplicate entry: {key!r}")
        seen.add(key)
    encoded = json.dumps(pack, ensure_ascii=False, indent=2).encode("utf-8")
    if len(encoded) > MAX_BYTES:
        raise ValueError(f"Serialized pack exceeds {MAX_BYTES} bytes: {len(encoded)}")


def build_summary_markdown(
    added: List[Tuple[str, str, int, bool, List[str]]],
    source_stats: List[str],
    version: str,
) -> str:
    lines = [
        f"## 台灣網路熱門詞彙每週更新草稿（`{version}`）",
        "",
        "### 資料來源狀態",
    ]
    for s in source_stats:
        lines.append(f"- {s}")
    lines.append("")
    if not added:
        lines.append("本週無新增候選詞。")
        return "\n".join(lines) + "\n"

    lines.extend([
        f"### 新增候選詞（共 {len(added)} 筆，請人工審核後再 Merge）",
        "",
        "| 詞彙 | 台灣注音 | 建議權重 | 需確認 | 備註 |",
        "| :--- | :--- | :---: | :---: | :--- |",
    ])
    for w, r, p, needs_review, notes in added:
        flag = "⚠️ 是" if needs_review else "OK"
        note_text = "、".join(notes) if notes else "—"
        lines.append(f"| {w} | `{r}` | {p} | {flag} | {note_text} |")
    lines.extend([
        "",
        "> 提醒：此 PR 不會自動合併。請刪掉不需要的一次性新聞詞，並特別確認標記 ⚠️ 的多音字注音。",
    ])
    return "\n".join(lines) + "\n"


def main() -> int:
    parser = argparse.ArgumentParser(description="Fetch Taiwan trending hotwords and update JSON pack.")
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    parser.add_argument("--summary", type=Path, default=None)
    parser.add_argument("--max-new", type=int, default=20)
    parser.add_argument("--dry-run", action="store_true")
    args = parser.parse_args()

    char_readings, known_words = load_dict_tables()
    if args.output.exists():
        pack = json.loads(args.output.read_text(encoding="utf-8"))
    else:
        pack = {"schemaVersion": 1, "version": "", "updatedAt": "", "entries": []}

    existing_words = set(known_words)
    for item in pack.get("entries", []):
        existing_words.add(item["w"])

    all_titles: List[str] = []
    source_stats: List[str] = []

    try:
        t_titles = fetch_google_trends_tw()
        all_titles.extend(t_titles)
        source_stats.append(f"Google Trends TW：抓到 {len(t_titles) // 2} 筆")
    except (urllib.error.URLError, ET.ParseError, TimeoutError, OSError) as exc:
        source_stats.append(f"Google Trends TW：失敗（{exc}）")

    for board in PTT_BOARDS:
        try:
            b_titles = fetch_ptt_board(board)
            all_titles.extend(b_titles)
            source_stats.append(f"PTT {board}：抓到 {len(b_titles)} 篇")
        except (urllib.error.URLError, TimeoutError, OSError) as exc:
            source_stats.append(f"PTT {board}：失敗（{exc}）")

    candidates = extract_candidates(all_titles, existing_words, min_count=2, max_new=args.max_new * 2)
    added_rows: List[Tuple[str, str, int, bool, List[str]]] = []
    for word, cnt in candidates:
        if len(added_rows) >= args.max_new:
            break
        reading, needs_review, notes = annotate_word(word, char_readings)
        if not reading:
            continue
        weight = min(5000, 2800 + cnt * 250)
        added_rows.append((word, reading, weight, needs_review, notes))

    today = dt.datetime.now(dt.timezone(dt.timedelta(hours=8)))
    version = today.strftime("%Y.%m.%d")
    updated_at = today.isoformat(timespec="seconds")

    if added_rows:
        new_entries = list(pack.get("entries", []))
        for w, r, p, _, _ in added_rows:
            new_entries.append({"w": w, "r": r, "p": p})
        # Keep pack within MAX_ENTRIES (retain highest-weight / newest entries).
        if len(new_entries) > MAX_ENTRIES:
            new_entries = new_entries[-MAX_ENTRIES:]
        new_pack = {
            "schemaVersion": 1,
            "version": version,
            "updatedAt": updated_at,
            "entries": new_entries,
        }
        validate_pack(new_pack)
        if not args.dry_run:
            args.output.parent.mkdir(parents=True, exist_ok=True)
            args.output.write_text(json.dumps(new_pack, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    summary_md = build_summary_markdown(added_rows, source_stats, version)
    if args.summary:
        args.summary.parent.mkdir(parents=True, exist_ok=True)
        args.summary.write_text(summary_md, encoding="utf-8")
    else:
        print(summary_md)
    return 0


if __name__ == "__main__":
    sys.exit(main())
