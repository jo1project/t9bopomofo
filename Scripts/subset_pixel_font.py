#!/usr/bin/env python3
"""Subset Cubic 11 into a tiny keycap-only pixel font for T9Bopomofo (Option B).

Usage:
    python Scripts/subset_pixel_font.py <path/to/Cubic_11.ttf> [output.ttf]
"""

import os
import sys
from fontTools import subset
from fontTools.ttLib import TTFont


BOPOMOFO = "ㄅㄆㄇㄈㄉㄊㄋㄌㄍㄎㄏㄐㄑㄒㄓㄔㄕㄖㄗㄘㄙㄧㄨㄩㄚㄛㄜㄝㄞㄟㄠㄡㄢㄣㄤㄥㄦ"
TONES = "ˉˊˇˋ˙"
FULLWIDTH_PUNCT = "。，？！、…：；「」『』（）～—"
CJK_LABELS = "空格換行注音清空刪除符號數字"
UI_SYMBOLS = "⌫⇧⇪⏎↵▼▲↓✦"
ASCII_PRINTABLE = "".join(chr(c) for c in range(0x20, 0x7F))

REQUIRED_CHARS = (
    ASCII_PRINTABLE
    + BOPOMOFO
    + TONES
    + FULLWIDTH_PUNCT
    + "空格換行注音"
)


def main() -> int:
    if len(sys.argv) < 2:
        print("Usage: python Scripts/subset_pixel_font.py <input.ttf> [output.ttf]", file=sys.stderr)
        return 1

    input_path = sys.argv[1]
    output_path = sys.argv[2] if len(sys.argv) >= 3 else os.path.join("Resources", "fonts", "T9PixelKeys.ttf")

    os.makedirs(os.path.dirname(os.path.abspath(output_path)), exist_ok=True)

    target_text = ASCII_PRINTABLE + BOPOMOFO + TONES + FULLWIDTH_PUNCT + CJK_LABELS + UI_SYMBOLS

    font = TTFont(input_path)
    options = subset.Options()
    options.layout_features = ["*"]
    options.name_IDs = ["*"]
    options.notdef_glyph = True
    options.notdef_outline = True
    options.recommended_glyphs = True
    options.glyph_names = False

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

    missing_required = [ch for ch in REQUIRED_CHARS if ord(ch) not in cmap]
    missing_optional = [ch for ch in (CJK_LABELS + UI_SYMBOLS) if ord(ch) not in cmap and ch not in REQUIRED_CHARS]

    size_bytes = os.path.getsize(output_path)
    print(f"Saved subset font: {output_path}")
    print(f"Size: {size_bytes:,} bytes ({size_bytes / 1024:.1f} KB)")
    print(f"PostScript name (nameID=6): {ps_name}")
    print(f"Glyph count in cmap: {len(cmap)}")
    if missing_optional:
        print(f"Missing optional symbols (will use pixel icons or fallback): {''.join(missing_optional)}")
    if missing_required:
        print(f"ERROR: Missing required characters: {''.join(missing_required)}", file=sys.stderr)
        return 2

    print("Assertion passed: all Bopomofo, tones, ASCII, full-width punctuation, and core labels present.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
