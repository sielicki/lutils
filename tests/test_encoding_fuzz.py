# SPDX-License-Identifier: Apache-2.0
"""Regression checks for reproducible encoding comparisons and saved replays."""

from contextlib import redirect_stdout
from dataclasses import replace
import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from differential import decode_case, main as replay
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

    def test_replay_requires_original_bytes_even_when_every_program_agrees(self):
        case = next(inputs("basenc", 17, 1))
        with tempfile.TemporaryDirectory() as tmp:
            directory = Path(tmp)
            record = directory / (case.name + ".json")
            wrong = (0, b"wrong", b"", ())
            with patch("encoding_fuzz.compare", return_value=("pass", wrong, wrong, wrong)), \
                 self.assertRaisesRegex(RuntimeError, "decoded bytes"):
                check(directory, case, directory, 17, expected=b"\x00\xff")
            argv = ["differential.py", "--replay", str(record), "--no-build", "--bin", tmp]
            for data, status in ((b"wrong", 1), (b"\x00\xff", 0)):
                result = (0, data, b"", ())
                with patch("sys.argv", argv), patch("differential.SOURCES", directory), \
                     patch("differential.compare", return_value=("pass", result, result, result)), \
                     redirect_stdout(io.StringIO()):
                    self.assertEqual(replay(), status)

    def test_process_failure_preserves_input(self):
        case = next(inputs("base64", 17, 1))
        with tempfile.TemporaryDirectory() as tmp:
            with patch("encoding_fuzz.compare", side_effect=RuntimeError("signal")), \
                 self.assertRaisesRegex(RuntimeError, "signal"):
                check(Path("bin"), case, Path(tmp), 17)
            record = json.loads((Path(tmp) / (case.name + ".json")).read_text())
            self.assertEqual(decode_case(record["case"]), replace(case, name="replay"))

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
