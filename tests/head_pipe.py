# SPDX-License-Identifier: Apache-2.0
"""Verify that head exits with a live writer still holding stdin open."""

import os
from pathlib import Path
import subprocess
import unittest


from commands import DEFAULT_BIN, command


BINARY = Path(os.environ.get("LUTILS_BIN", DEFAULT_BIN)).resolve()


class HeadPipeTests(unittest.TestCase):
    def test_prefix_without_eof(self):
        for args, data, expected in [
            (["-n", "0"], b"", b""),
            (["-c", "0"], b"", b""),
            (["-n", "1"], b"first\n", b"first\n"),
            (["-n", "+2"], b"one\ntwo\n", b"one\ntwo\n"),
            (["-c", "+3"], b"a\0b", b"a\0b"),
            (["-z", "-n", "1"], b"a\nb\0", b"a\nb\0"),
            (["-q", "-n", "1", "-", "-"], b"one\ntwo\nextra", b"one\ntwo\n"),
            (["-q", "-c", "2", "-", "-"], b"abcdef", b"abcd"),
        ]:
            with self.subTest(args=args), subprocess.Popen(
                [*command(BINARY, "head"), *args], stdin=subprocess.PIPE,
                stdout=subprocess.PIPE, stderr=subprocess.PIPE,
            ) as proc:
                try:
                    proc.stdin.write(data)
                    proc.stdin.flush()
                    # communicate() would close stdin, masking a read to EOF.
                    status = proc.wait(timeout=5)
                finally:
                    if proc.poll() is None:
                        proc.kill()
                self.assertEqual(status, 0, proc.stderr.read())
                self.assertEqual(proc.stdout.read(), expected)


if __name__ == "__main__":
    unittest.main()
