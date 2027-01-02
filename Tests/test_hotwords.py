import json
import sys
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT / "Scripts"))
sys.path.insert(0, str(ROOT / "Tests"))

import fetch_tw_hotwords as hw  # noqa: E402
import test_engine_ref as ref  # noqa: E402

PACK_PATH = ROOT / "site" / "data" / "hotwords_tw.json"


class TestHotwordsPackAndCollector(unittest.TestCase):
    def test_seed_pack_valid(self) -> None:
        raw = PACK_PATH.read_bytes()
        self.assertLessEqual(len(raw), hw.MAX_BYTES)
        pack = json.loads(raw.decode("utf-8"))
        hw.validate_pack(pack)
        self.assertGreaterEqual(len(pack["entries"]), 25)

        for item in pack["entries"]:
            digits = ref.encode_reading(item["r"])
            self.assertTrue(digits, f"Empty T9 encoding for {item}")
            self.assertEqual(len(item["r"].split(" ")), len(item["w"]))

    def test_seed_pack_readings_in_dictionaries(self) -> None:
        char_readings, _ = hw.load_dict_tables()
        pack = json.loads(PACK_PATH.read_text(encoding="utf-8"))
        for item in pack["entries"]:
            for ch, syl in zip(item["w"], item["r"].split(" ")):
                known_syls = {rd for rd, _ in char_readings.get(ch, [])}
                self.assertIn(
                    syl,
                    known_syls,
                    f"Syllable {syl!r} for {ch!r} in {item['w']!r} not in known dictionaries: {sorted(known_syls)}",
                )

    def test_extract_candidates_dedup_and_stopwords(self) -> None:
        titles = [
            "[閒聊] 最近脆友都在講脆友海巡",
            "[問卦] 脆友是不是很愛用海巡",
            "Re: 台灣新聞真的好扯",
        ]
        found = hw.extract_candidates(titles, existing_words={"好扯"}, min_count=2, max_new=10)
        words = [w for w, _ in found]
        self.assertIn("脆友", words)
        self.assertIn("海巡", words)
        self.assertNotIn("好扯", words)
        self.assertNotIn("台灣", words)
        self.assertNotIn("新聞", words)

    def test_annotate_word_flags_polyphone(self) -> None:
        fake_chars = {
            "脆": [("ㄘㄨㄟˋ", 1000)],
            "友": [("ㄧㄡˇ", 5000)],
            "彈": [("ㄊㄢˊ", 2000), ("ㄉㄢˋ", 1800)],
        }
        rd, review, notes = hw.annotate_word("脆友", fake_chars)
        self.assertEqual(rd, "ㄘㄨㄟˋ ㄧㄡˇ")
        self.assertFalse(review)
        self.assertEqual(notes, [])

        rd2, review2, notes2 = hw.annotate_word("彈彈", fake_chars)
        self.assertEqual(rd2, "ㄊㄢˊ ㄊㄢˊ")
        self.assertTrue(review2)
        self.assertTrue(any("彈" in n for n in notes2))

    def test_annotate_missing_char(self) -> None:
        rd, review, _ = hw.annotate_word("囧喵", {"喵": [("ㄇㄧㄠ", 500)]})
        self.assertIsNone(rd)
        self.assertTrue(review)

    def test_validate_pack_rejects_bad_weight(self) -> None:
        bad = {
            "schemaVersion": 1,
            "version": "2027.01.02",
            "updatedAt": "2027-01-02T00:00:00+08:00",
            "entries": [{"w": "脆友", "r": "ㄘㄨㄟˋ ㄧㄡˇ", "p": 99_999}],
        }
        with self.assertRaises(ValueError):
            hw.validate_pack(bad)


if __name__ == "__main__":
    unittest.main()
