# SPDX-License-Identifier: Apache-2.0
"""New reference suites must preserve baseline cases and unique failure labels."""

from pathlib import Path
from types import SimpleNamespace
import unittest
from unittest.mock import patch

from command_cases import busybox, coreutils, extend_corpus
from corpus import Case, permute_locales


class CommandCasesTests(unittest.TestCase):
    def load(self, existing, cases):
        module = SimpleNamespace(CASES=cases)
        with patch("command_cases.Path.glob", return_value=[Path("split.py")]), \
             patch("command_cases.import_module", return_value=module):
            return extend_corpus(existing)

    def test_existing_baseline_and_both_providers_run_in_both_locales(self):
        baseline = Case("basic", "split", "baseline", reference="gnu")
        added = coreutils("split", "partial", ["-b", "2"], stdin=b"a\x00b")
        combined = self.load([baseline], added)
        self.assertEqual(combined, [baseline, *added])
        with patch("corpus.validate_locale"):
            expanded = permute_locales(combined)
        self.assertEqual(len(expanded), 6)
        self.assertEqual({(c.family, c.locale, c.stdin) for c in expanded[2:]},
                         {(f, loc, b"a\x00b") for f in ("gnu", "uutils")
                          for loc in ("C", "C.UTF-8")})

    def test_busybox_dispatch_and_locales(self):
        from reference import reference_command
        case = busybox("cat", "binary", ["-"], stdin=b"\x00")
        self.assertEqual((case.family, case.reference), ("behavior", "busybox"))
        with patch("corpus.validate_locale"):
            self.assertEqual(len(permute_locales([case])), 2)
        with patch.dict("os.environ", LUTILS_BUSYBOX_BIN="/test/bin"), \
             patch("reference.Path.is_file", return_value=True), \
             patch("reference.busybox_applets", return_value={"cat"}):
            self.assertEqual(reference_command(case.reference, case.util),
                             ["/test/bin/busybox", "cat"])
            with self.assertRaisesRegex(RuntimeError, "no disabled applet"):
                reference_command("busybox", "disabled")

    def test_invalid_modules_fail_loudly(self):
        case = Case("gnu", "split", "partial")
        for cases, message in (([], "no reference cases"), ([case, case], "duplicate"),
                               ([Case("gnu", "cat", "wrong")], "unexpected utility")):
            with self.subTest(message=message), self.assertRaisesRegex(ValueError, message):
                self.load([], cases)
        with self.assertRaisesRegex(ValueError, "duplicate"):
            self.load([case], [case])
