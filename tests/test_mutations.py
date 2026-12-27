# SPDX-License-Identifier: Apache-2.0
"""Distinguish surviving changes, detected changes and test setup errors."""

from pathlib import Path
import unittest
from unittest.mock import patch

from bazel_corpus import detect_mutation
from corpus import Case


class MutationTests(unittest.TestCase):
    def setUp(self):
        self.exe = Path(__file__)
        self.case = Case("gnu", self.exe.name, "sample")

    def check(self, observations):
        with patch("bazel_corpus.compare_case", side_effect=observations):
            return detect_mutation(self.exe, [self.case] * len(observations), Path("sources"))

    def test_survivor_and_detection(self):
        self.assertEqual(self.check([("", "")]), "")
        self.assertEqual(self.check([("", ""), ("changed stdout", "bad")]), "changed stdout")

    def test_infrastructure_errors_do_not_score(self):
        with self.assertRaisesRegex(RuntimeError, "timeout"):
            self.check([("", "timeout")])
        with self.assertRaises(FileNotFoundError):
            detect_mutation(self.exe / "missing", [self.case], Path("sources"))
        with self.assertRaises(ValueError):
            detect_mutation(self.exe, [Case("gnu", "other", "bad")], Path("sources"))
