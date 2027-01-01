#!/usr/bin/env python3
"""Subset Pop Gothic CJK TC into a leaner Y2K candidate font for T9Bopomofo.

Usage:
    python Scripts/subset_candidate_font.py <path/to/PopGothicCjkTc-Regular.ttf> [output.ttf]
"""

import os
import sys
from pathlib import Path

from fontTools import subset
from fontTools.ttLib import TTFont


BOPOMOFO = "ㄅㄆㄇㄈㄉㄊㄋㄌㄍㄎㄏㄐㄑㄒㄓㄔㄕㄖㄗㄘㄙㄧㄨㄩㄚㄛㄜㄝㄞㄟㄠㄡㄢㄣㄤㄥㄦ"
TONES = "ˉˊˇˋ˙"
FULLWIDTH_PUNCT = "。，？！、…：；「」『』（）～—✦♥·．・"
ASCII_PRINTABLE = "".join(chr(c) for c in range(0x20, 0x7F))
VERIFY_CHARS = "可愛臺灣蝴蝶結洋裝貓咪謝謝"
DICT_FILES = (
    Path("Resources/chewing/chewing_base.dict.yaml"),
    Path("Resources/chewing/taiwan_phrases.dict.yaml"),
)


def collect_target_chars() -> str:
    chars = set(ASCII_PRINTABLE + BOPOMOFO + TONES + FULLWIDTH_PUNCT)
    for path in DICT_FILES:
        if not path.exists():
            raise FileNotFoundError(f"Missing dictionary file: {path}")
        with path.open("r", encoding="utf-8") as f:
            for line in f:
                if not line or line.startswith("#") or "\t" not in line:
                    continue
                word = line.split("\t", 1)[0]
                chars.update(word)
    return "".join(sorted(chars))


def main() -> int:
    if len(sys.argv) < 2:
        print("Usage: python Scripts/subset_candidate_font.py <input.ttf> [output.ttf]", file=sys.stderr)
        return 1

    input_path = sys.argv[1]
    output_path = sys.argv[2] if len(sys.argv) >= 3 else os.path.join("Resources", "fonts", "T9PopGothic.ttf")
    os.makedirs(os.path.dirname(os.path.abspath(output_path)), exist_ok=True)

    target_text = collect_target_chars()
    print(f"Target unique characters: {len(target_text):,}")

    font = TTFont(input_path)
    options = subset.Options()
    options.layout_features = ["*"]
    options.name_IDs = ["*"]
    options.notdef_glyph = True
    options.notdef_outline = True
    options.recommended_glyphs = True
    options.glyph_names = False
    options.hinting = False

    subsetter = subset.Subsetter(options=options)
    subsetter.populate(text=target_text)
    subsetter.subset(font)
    font.save(output_path)

    out_font = TTFont(output_path)
    cmap = out_font.getBestCmap() or {}
    ps_name = None
    for record in out_font["name"].names:
        if record.nameID == 6:
            try:
                ps_name = record.toUnicode()
                break
            except Exception:
                continue

    size_bytes = os.path.getsize(output_path)
    print(f"Saved subset font: {output_path}")
    print(f"Size: {size_bytes:,} bytes ({size_bytes / (1024 * 1024):.2f} MB)")
    print(f"PostScript name (nameID=6): {ps_name}")
    print(f"Glyph count in cmap: {len(cmap):,}")

    if ps_name != "PopGothicCjkTc-Regular":
        print(f"ERROR: Unexpected PostScript name: {ps_name}", file=sys.stderr)
        return 2

    missing_verify = [ch for ch in VERIFY_CHARS if ord(ch) not in cmap]
    if missing_verify:
        print(f"ERROR: Missing verification characters: {''.join(missing_verify)}", file=sys.stderr)
        return 3

    print(f"Assertion passed: PostScript name matches and all verify chars ({VERIFY_CHARS}) present.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
