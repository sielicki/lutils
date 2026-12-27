# SPDX-License-Identifier: Apache-2.0
"""Keep the procps boundary case separate from the lutils expectation."""

from contextlib import redirect_stderr
import io
from pathlib import Path
import unittest
from unittest.mock import patch

from corpus import Case, compare_case


class UptimeTests(unittest.TestCase):
    exact = (0, b"1970-01-01 23:59:59\n", b"", ())
    next_second = (0, b"1970-01-02 00:00:00\n", b"", ())

    def compare(self, reference, actual, option="-s"):
        case = Case("behavior", "uptime", "since", (option,), reference="procps")

        def execute(binary, case, *, elapsed_out):
            elapsed_out.append(0.01)
            return reference if binary == ["procps"] else actual

        with patch("corpus.reference_command", return_value=["procps"]), \
             patch("corpus.execute", side_effect=execute), \
             patch.object(Path, "read_text", return_value="cpu 1 2\nbtime 86399\n"):
            return compare_case(Path("lutils"), case, Path("sources"))

    def test_only_procps_may_report_the_following_second(self):
        for option in ("-s", "--since"):
            with self.subTest(option=option), redirect_stderr(io.StringIO()) as log:
                self.assertEqual(self.compare(self.exact, self.exact, option), ("", ""))
                self.assertEqual(log.getvalue(), "")
                self.assertEqual(self.compare(self.next_second, self.exact, option), ("", ""))
                self.assertIn("kernel btime", log.getvalue())
                signature, _ = self.compare(self.next_second, self.next_second, option)
                self.assertEqual(signature, "behavior/uptime/since [C] stdout")

    def test_other_procps_differences_abort(self):
        for bad in ((0, b"1970-01-02 00:00:01\n", b"", ()),
                    (0, self.exact[1].strip(), b"", ()),
                    (1, self.exact[1], b"", ()),
                    (0, self.next_second[1], b"warning", ()),
                    (0, self.exact[1], b"", ("extra",))):
            with self.subTest(bad=bad), self.assertRaisesRegex(RuntimeError, "invalid reference"):
                self.compare(bad, self.exact)
