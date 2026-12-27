# SPDX-License-Identifier: Apache-2.0
"""CI must run expected mismatches and reject new or stale ones."""

from contextlib import redirect_stdout
import io
from pathlib import Path
import unittest
from unittest.mock import patch

from corpus import Case, run_cases
from reference import ExecutionTimeout


class CorpusGateTests(unittest.TestCase):
    case = Case("netbsd", "cat", "align", expected=b"ok")
    known = frozenset({"netbsd/cat/align [C] stdout"})

    def run_one(self, result, known):
        log = io.StringIO()

        def execute(_binary, _case, *, elapsed_out):
            if isinstance(result, Exception):
                raise result
            elapsed_out.append(0.0)
            return result

        with patch("corpus.execute", side_effect=execute), redirect_stdout(log):
            failures, total = run_cases(Path("lutils"), [self.case], Path("sources"),
                                        known=known, jobs=2)
        self.assertEqual(total, 1)
        return failures, log.getvalue()

    def test_known_difference_still_counts_as_failing(self):
        mismatch = (0, b"wrong", b"", ())
        errors, log = self.run_one(mismatch, self.known)
        self.assertEqual(errors, 0)
        self.assertIn("Known difference: netbsd/cat/align [C]", log)
        self.assertIn("0/1 cases passed", log)
        self.assertGreater(self.run_one(mismatch, frozenset())[0], 0)

    def test_fixes_require_removing_the_entry(self):
        errors, log = self.run_one((0, b"ok", b"", ()), self.known)
        self.assertGreater(errors, 0)
        self.assertIn("Stale expectation", log)

    def test_changed_fields_crashes_and_timeouts_fail(self):
        for result in ((1, b"wrong", b"", ()), (-9, b"wrong", b"", ()),
                       ExecutionTimeout("timeout")):
            with self.subTest(result=result):
                self.assertGreater(self.run_one(result, self.known)[0], 0)
