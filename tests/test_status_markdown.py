# SPDX-License-Identifier: Apache-2.0
"""Check that the generated status table remains valid GitHub Markdown."""

from pathlib import Path
import re
import tempfile
import unittest
from unittest.mock import patch

from corpus import implemented_utilities, tracked_utilities, utility_rows


class StatusMarkdownTests(unittest.TestCase):
    def test_inventory_distinguishes_missing_commands_and_shared_names(self):
        with tempfile.TemporaryDirectory() as tmp:
            readme = Path(tmp) / "README.md"
            readme.write_text("| Grep | `grep` | Yes | GNU corpus |\n"
                              "| BusyBox | `grep` | Yes | GNU corpus |\n"
                              "| BusyBox | `egrep` | No | — |\n")
            rows = utility_rows(readme)
        self.assertEqual(len(rows), 3)
        with patch("corpus.utility_rows", return_value=rows):
            self.assertEqual(tracked_utilities(), {"grep", "egrep"})
            self.assertEqual(implemented_utilities(), {"grep"})

    def test_reject_inconsistent_or_duplicate_inventory_rows(self):
        with tempfile.TemporaryDirectory() as tmp:
            readme = Path(tmp) / "README.md"
            for project, status in [("Grep", "Yes"), ("BusyBox", "No")]:
                readme.write_text("| Grep | `grep` | Yes | GNU corpus |\n"
                                  f"| {project} | `grep` | {status} | — |\n")
                with self.subTest(project=project), self.assertRaises(RuntimeError):
                    utility_rows(readme)

    def test_table_rows_match_header_width(self):
        status = Path(__file__).with_name("STATUS.md").read_text().splitlines()
        start = next(i for i, line in enumerate(status)
                     if line.startswith("| Project") and "| Utility" in line)
        table = []
        for line in status[start:]:
            if not line.startswith("|"):
                break
            table.append(line)
        self.assertGreater(len(table), 2)
        columns = table[0].count("|") - 1
        self.assertEqual(columns, 13)
        separators = [cell.strip() for cell in table[1].strip("|").split("|")]
        self.assertTrue(all(re.fullmatch(r":?-{3,}:?", cell) for cell in separators))
        for line in table[1:]:
            self.assertEqual(line.count("|") - 1, columns, line)


if __name__ == "__main__":
    unittest.main()
