# SPDX-License-Identifier: Apache-2.0
"""Invariants for the fixed differential stream sweep."""

import unittest

from corpus import Case
from stream_probes import stream_probes


class StreamProbeTests(unittest.TestCase):
    def test_reproducible_and_distinct(self):
        probes = stream_probes()
        self.assertTrue(probes)
        self.assertEqual(probes, stream_probes())
        self.assertEqual(len(probes), len({case.name for case in probes}))
        self.assertEqual(len(probes), len({(c.util, c.args, c.stdin) for c in probes}))

    def test_small_stdin_cases_before_locale_expansion(self):
        for case in stream_probes():
            with self.subTest(name=case.name):
                self.assertIsInstance(case.stdin, bytes)
                self.assertLessEqual(len(case.stdin), 256)
                self.assertEqual(case, Case("gnu", case.util, case.name,
                                            args=case.args, stdin=case.stdin))
                for arg in case.args:
                    self.assertNotIn("\0", arg)
