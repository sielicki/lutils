# SPDX-License-Identifier: Apache-2.0
"""Regression checks for the reference corpus inventory."""

from dataclasses import replace
import unittest

from corpus import Case
from coverage_depth import Depth, render, summarize


class CoverageDepthTests(unittest.TestCase):
    def test_repeated_input_counts_once_across_locales_and_providers(self):
        case = Case("gnu", "cat", "raw", stdin=b"\xff")
        corpus = [case, replace(case, locale="C.UTF-8"),
                  replace(case, family="uutils", name="binary"),
                  replace(case, family="behavior", reference="gnu", min_runtime=0.1),
                  replace(case, output_limit=3)]
        self.assertEqual(summarize({"cat"}, corpus)["cat"],
                         Depth(1, 0, ("gnu", "uutils"), False))

    def test_arguments_bytes_fixtures_and_pwd_distinguish_inputs(self):
        case = Case("gnu", "cat", "base")
        corpus = [case, replace(case, args=("-",)), replace(case, stdin=b"\x00"),
                  replace(case, files=(("a", b"1"),)), replace(case, files=(("a", b"2"),)),
                  replace(case, dirs=("dir",)), replace(case, links=(("a", "b"),)),
                  replace(case, pwd_suffix="alias"), replace(case, pwd_suffix="./alias")]
        self.assertEqual(summarize({"cat"}, corpus)["cat"].references, len(corpus))

    def test_literal_empty_output_and_absent_cases_stay_separate(self):
        literal = Case("freebsd", "head", "empty", expected=b"")
        corpus = [literal, replace(literal, util="cat"),
                  Case("gnu", "cat", "empty")]
        report = render(summarize({"head", "cat", "uncovered"}, corpus))
        self.assertIn("No corpus cases **1** — `uncovered`", report)
        self.assertIn("Literal expectations only **1** — `head`", report)
        self.assertIn("| `cat` | 1 | 1 | gnu |", report)
        self.assertIn("Possible validation-only coverage **0**", report)

    def test_validation_marker_must_appear_in_every_reference_input(self):
        bad = Case("basic", "who", "baseline", ("--invalid-option",), reference="gnu")
        missing = replace(bad, args=("missing-utmp",))
        valid = replace(bad, name="invalid", args=("-q",))
        self.assertTrue(summarize({"who"}, [bad, missing])["who"].validation_candidate)
        self.assertFalse(summarize({"who"}, [bad, valid])["who"].validation_candidate)

    def test_thin_group_excludes_single_inputs_and_stops_at_four(self):
        sizes = {"a": 1, "b": 2, "c": 4, "d": 5}
        corpus = [Case("gnu", util, "variant", (str(i),))
                  for util, size in sizes.items() for i in range(size)]
        report = render(summarize(set(sizes), corpus))
        self.assertIn("one reference input **1**", report)
        self.assertIn("two to four reference inputs **2**", report)
