# SPDX-License-Identifier: Apache-2.0
import unittest

from verification import classify, render


class VerificationTests(unittest.TestCase):
    def test_assumptions(self):
        self.assertEqual(classify(set()), "standard axioms only")
        self.assertEqual(classify({"propext", "Quot.sound"}), "standard axioms only")
        self.assertEqual(classify({"Lean.trustCompiler"}), "additional assumptions")
        with self.assertRaises(ValueError):
            classify({"sorryAx"})

    def test_bindings_are_counted_once_across_callers(self):
        report = render({"A.prop": "A"}, {"lu_f": {"A", "B"}}, {"A", "B"}, {"A.prop": set()})
        self.assertIn("**1 of 2**", report)
        self.assertIn("| `lu_f` | `A`, `B` |", report)
        self.assertIn("without an indexed theorem</summary>\n\n`B`", report)
