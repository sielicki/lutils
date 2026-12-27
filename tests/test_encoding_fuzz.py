"""Regression checks for reproducible encoding comparisons and saved replays."""

from dataclasses import replace
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from differential import decode_case
from encoding_fuzz import FORMATS, check, inputs


class EncodingFuzzTests(unittest.TestCase):
    def test_reproducible_bounded_aligned_inputs(self):
        cases = list(inputs("basenc", 17, 54))
        self.assertEqual(cases, list(inputs("basenc", 17, 54)))
        self.assertNotEqual(cases, list(inputs("basenc", 18, 54)))
        self.assertEqual({(case.args[0], case.locale) for case in cases},
                         {("--" + fmt, loc) for fmt in FORMATS for loc in ("C", "C.UTF-8")})
        for case in cases:
            self.assertTrue(0 < len(case.stdin) <= 512)
            if case.args[0] == "--z85":
                self.assertEqual(len(case.stdin) % 4, 0)

    def test_mismatch_writes_original_and_reduced_replays(self):
        case = next(inputs("basenc", 17, 1))
        good, wrong = (0, b"good", b"", ()), (0, b"bad", b"", ())
        small = replace(case, stdin=b"\xff")
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            with patch("encoding_fuzz.compare", return_value=("lutils mismatch", good, good, wrong)), \
                 patch("encoding_fuzz.shrink", return_value=small), self.assertRaises(RuntimeError):
                check(Path("bin"), case, directory, 17)
            for suffix, expected in ((".json", case), (".min.json", small)):
                data = json.loads((directory / (case.name + suffix)).read_text())
                self.assertEqual(decode_case(data["case"]), replace(expected, name="replay"))
