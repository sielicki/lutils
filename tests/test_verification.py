# SPDX-License-Identifier: Apache-2.0
from pathlib import Path
from tempfile import TemporaryDirectory
import unittest

from verification import classify, inventory, render


class VerificationTests(unittest.TestCase):
    def test_inventory_preserves_lean_identifier_punctuation(self):
        with TemporaryDirectory() as directory:
            root = Path(directory)
            source = root / "Grid.lean"
            source.write_text(
                "namespace Cal\n"
                "theorem Grid.day?_eq_some_iff : True := trivial\n"
                "public lemma Grid.day!_eq : True := trivial\n"
                "end Cal\n"
            )
            theorems, _, _ = inventory(root)
            self.assertEqual(set(theorems), {"Cal.Grid.day?_eq_some_iff", "Cal.Grid.day!_eq"})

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
