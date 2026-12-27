#!/usr/bin/env python3
"""Unit tests for Scripts/resolve_next_version.py."""

from __future__ import annotations

import pathlib
import sys
import unittest

ROOT = pathlib.Path(__file__).resolve().parent.parent
sys.path.insert(0, str(ROOT / "Scripts"))

import resolve_next_version as rnv  # noqa: E402


def _encode_der_sig(r_bytes: bytes, s_bytes: bytes) -> bytes:
    r_part = b"\x02" + bytes([len(r_bytes)]) + r_bytes
    s_part = b"\x02" + bytes([len(s_bytes)]) + s_bytes
    body = r_part + s_part
    return b"\x30" + bytes([len(body)]) + body


class TestResolveNextVersion(unittest.TestCase):
    def test_parse_version(self) -> None:
        self.assertEqual(rnv.parse_version("1.0.8"), (1, 0, 8))
        self.assertEqual(rnv.parse_version(" 2.3 "), (2, 3))
        self.assertIsNone(rnv.parse_version(""))
        self.assertIsNone(rnv.parse_version("1.0.a"))
        self.assertIsNone(rnv.parse_version("v1.0.8"))

    def test_compare_versions(self) -> None:
        self.assertEqual(rnv.compare_versions("1.0.8", "1.0.8"), 0)
        self.assertEqual(rnv.compare_versions("1.0.8", "1.0.9"), -1)
        self.assertEqual(rnv.compare_versions("1.0.10", "1.0.9"), 1)
        self.assertEqual(rnv.compare_versions("1.1", "1.1.0"), 0)
        self.assertEqual(rnv.compare_versions("1.1", "1.0.9"), 1)

    def test_bump_patch(self) -> None:
        self.assertEqual(rnv.bump_patch("1.0.8"), "1.0.9")
        self.assertEqual(rnv.bump_patch("1.0.9"), "1.0.10")
        self.assertEqual(rnv.bump_patch("1.1"), "1.1.1")

    def test_resolve_version_equal_to_asc_max(self) -> None:
        ver, asc_max = rnv.resolve_version("1.0.8", ["1.0.6", "1.0.8", "1.0.7"])
        self.assertEqual(ver, "1.0.9")
        self.assertEqual(asc_max, "1.0.8")

    def test_resolve_version_lower_than_asc_max(self) -> None:
        ver, asc_max = rnv.resolve_version("1.0.7", ["1.0.8", "1.0.10"])
        self.assertEqual(ver, "1.0.11")
        self.assertEqual(asc_max, "1.0.10")

    def test_resolve_version_already_higher_no_double_bump(self) -> None:
        ver, asc_max = rnv.resolve_version("1.0.9", ["1.0.7", "1.0.8"])
        self.assertEqual(ver, "1.0.9")
        self.assertEqual(asc_max, "1.0.8")

    def test_resolve_version_minor_jump(self) -> None:
        ver, asc_max = rnv.resolve_version("1.1.0", ["1.0.9", "1.0.10"])
        self.assertEqual(ver, "1.1.0")
        self.assertEqual(asc_max, "1.0.10")

    def test_resolve_version_empty_asc_fallback(self) -> None:
        ver, asc_max = rnv.resolve_version("1.0.8", [])
        self.assertEqual(ver, "1.0.8")
        self.assertIsNone(asc_max)

    def test_resolve_version_explicit_override(self) -> None:
        ver, asc_max = rnv.resolve_version("1.0.8", ["1.0.9"], override="2.0.0")
        self.assertEqual(ver, "2.0.0")
        self.assertEqual(asc_max, "1.0.9")

    def test_der_to_raw_es256(self) -> None:
        r32 = bytes(range(1, 33))
        s32 = bytes(range(33, 65))
        self.assertEqual(rnv.der_to_raw_es256(_encode_der_sig(r32, s32)), r32 + s32)

        # 33-byte positive integers with leading 0x00 sign byte
        r33 = b"\x00" + bytes([0x80]) + bytes(range(1, 32))
        s33 = b"\x00" + bytes([0xFF]) + bytes(range(2, 33))
        self.assertEqual(rnv.der_to_raw_es256(_encode_der_sig(r33, s33)), r33[1:] + s33[1:])

        # 31-byte short integers left-padded with 0x00
        r31 = bytes(range(1, 32))
        s31 = bytes(range(2, 33))
        self.assertEqual(
            rnv.der_to_raw_es256(_encode_der_sig(r31, s31)),
            b"\x00" + r31 + b"\x00" + s31,
        )

    def test_apply_to_project_yml(self) -> None:
        sample = (
            'settings:\n'
            '  BASE:\n'
            '    MARKETING_VERSION: "1.0.8"\n'
            '    CURRENT_PROJECT_VERSION: "100"\n'
            'targets:\n'
            '  T9Bopomofo:\n'
            '    settings:\n'
            '      MARKETING_VERSION: "1.0.8"\n'
            '      CURRENT_PROJECT_VERSION: "100"\n'
            '  T9Keyboard:\n'
            '    settings:\n'
            '      MARKETING_VERSION: "1.0.8"\n'
            '      CURRENT_PROJECT_VERSION: "100"\n'
        )
        mv, bv = rnv.read_project_versions(sample)
        self.assertEqual((mv, bv), ("1.0.8", 100))

        updated = rnv.apply_to_project_yml(sample, "1.0.9", 101)
        self.assertEqual(updated.count('MARKETING_VERSION: "1.0.9"'), 3)
        self.assertEqual(updated.count('CURRENT_PROJECT_VERSION: "101"'), 3)
        self.assertNotIn('MARKETING_VERSION: "1.0.8"', updated)
        self.assertNotIn('CURRENT_PROJECT_VERSION: "100"', updated)


if __name__ == "__main__":
    unittest.main()
