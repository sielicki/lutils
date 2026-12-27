# SPDX-License-Identifier: Apache-2.0
"""Only accept smaller inputs that still reproduce the observed difference."""

from pathlib import Path
import unittest
from unittest.mock import patch

from corpus import Case
from differential import shrink


class ShrinkTests(unittest.TestCase):
    good = (0, b"ok", b"", ())
    bad = (0, b"wrong", b"", ())
    mismatch = ("lutils mismatch", good, good, bad)
    case = Case("gnu", "cat", "binary", ("-", "in"), stdin=b"aa\x00bc",
                files=(("in", b"ab\xffcd"), ("other", b"discard")), locale="C.UTF-8")

    def test_keep_required_bytes_across_streams(self):
        def compare(_, case):
            if b"\x00" in case.stdin and b"\xff" in case.files[0][1]:
                return self.mismatch
            return "pass", self.good, self.good, self.good

        with patch("differential.compare", side_effect=compare):
            small = shrink(Path("bin"), self.case, self.mismatch)
        self.assertEqual(small, Case("gnu", "cat", "binary", ("-", "in"),
                                     stdin=b"\x00", files=(("in", b"\xff"), ("other", b"")),
                                     locale="C.UTF-8"))

    def test_budget_and_failure_kind(self):
        for result in (("reference timeout", None, None, None),
                       ("reference disagreement", self.good, (0, b"ok", b"?", ()), self.bad),
                       ("lutils mismatch", self.good, self.good, (0, b"ok", b"!", ())),
                       ("lutils mismatch", self.bad, self.bad, (1, b"ok", b"", ()))):
            with patch("differential.compare", return_value=result) as compare:
                self.assertEqual(shrink(Path("bin"), self.case, self.mismatch, budget=3), self.case)
                self.assertEqual(compare.call_count, 3)

    def test_no_trials_for_timeouts_or_disagreement_without_consensus_gap(self):
        with patch("differential.compare") as compare:
            for observation in (("lutils timeout", self.good, self.good, None),
                                ("reference disagreement", self.good, self.bad, self.good)):
                self.assertEqual(shrink(Path("bin"), self.case, observation), self.case)
            compare.assert_not_called()
