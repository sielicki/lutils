# SPDX-License-Identifier: Apache-2.0
"""Regression checks for differential sampling, classification and CI gating."""

from contextlib import redirect_stdout
from dataclasses import replace
import io
import json
from pathlib import Path
import tempfile
import unittest
from unittest.mock import patch

from corpus import Case
from differential import decode_case
from sweep import mutations, sweep


class SweepTests(unittest.TestCase):
    def test_balanced_samples_do_not_depend_on_other_applets(self):
        first = Case("gnu", "tail", "lines", stdin=b"one\ntwo")
        second = replace(first, util="cat")
        corpus = [first, second, replace(first, locale="C.UTF-8"),
                  replace(first, util="rm"), replace(first, util="head", stdin=b"x"*5000)]
        samples = mutations(corpus, 5, 3)
        self.assertEqual(len(samples), 9)
        self.assertEqual(mutations([first], 5, 3),
                         [s for s in samples if (s.util, s.locale) == ("tail", "C")])

    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.out = Path(temp.name)
        self.case = Case("gnu", "cp", "link", ("in", "out"), files=(("data", b"\xff"),),
                         links=(("in", "data"),), locale="C.UTF-8")
        self.good = (0, b"", b"", ())
        self.bad = (1, b"", b"failure", ())
        self.known = {"cp/link [C.UTF-8] status,stderr"}

    def check(self, result, known=()):
        with patch("sweep.compare", return_value=result), redirect_stdout(io.StringIO()):
            return sweep(Path("lutils"), [self.case], self.out, set(known))

    def test_consensus_gap_is_replayable_and_stale_gaps_fail(self):
        mismatch = ("lutils mismatch", self.good, self.good, self.bad)
        self.assertEqual(self.check(mismatch), 1)
        record = json.loads((self.out / "0000-cp.json").read_text())
        self.assertEqual(decode_case(record["case"]), replace(self.case, name="replay"))
        self.assertEqual(self.check(mismatch, self.known), 0)
        self.assertEqual(self.check(("lutils mismatch", self.good, self.good,
                                     (0, b"oops", b"", ())), self.known), 1)
        self.assertEqual(self.check(("pass", self.good, self.good, self.good), self.known), 1)

    def test_reference_split_is_separate_and_timeouts_always_fail(self):
        for value, label in ((self.good, "GNU"), (self.bad, "uutils"),
                             ((2, b"", b"", ()), "neither")):
            self.assertEqual(self.check(("reference disagreement", self.good,
                                         self.bad, value)), 0)
            self.assertIn(f"matches {label}", (self.out / "summary.md").read_text())
        # A disagreement about stderr must not mask a common stdout expectation.
        split = ("reference disagreement", self.good, self.bad, (0, b"oops", b"", ()))
        self.assertEqual(self.check(split), 1)
        self.assertEqual((self.out / "gaps.txt").read_text(), "cp/link [C.UTF-8] stdout\n")
        for result in ("reference timeout", "lutils timeout"):
            self.assertEqual(self.check((result, None, None, None)), 1)

    def test_empty_and_duplicate_sweeps_rejected(self):
        with self.assertRaisesRegex(ValueError, "empty"):
            sweep(Path("lutils"), [], self.out, set())
        with patch("sweep.compare", return_value=("pass", self.good, self.good, self.good)):
            with self.assertRaisesRegex(ValueError, "duplicate"):
                sweep(Path("lutils"), [self.case, self.case], self.out, set())
