# SPDX-License-Identifier: Apache-2.0
"""Invalid directory options must never change files or create a destination."""

from pathlib import Path
import subprocess
import sys
import tempfile


for utility in ("cp", "mv"):
    for options in (("-t", "missing", "a"), ("-t", "b", "a"),
                    ("-t", "out", "-T", "a", "b"), ("-T", "a", "b", "out"),
                    ("-tout", "--target-directory=out", "a"), ("a", "b", "-t")):
        with tempfile.TemporaryDirectory() as work:
            root = Path(work)
            (root / "a").write_text("one")
            (root / "b").write_text("two")
            (root / "out").mkdir()
            result = subprocess.run([sys.argv[1], utility, *options], cwd=root,
                                    capture_output=True, timeout=5)
            assert result.returncode == 1 and result.stderr, result
            assert (root / "a").read_text() == "one"
            assert (root / "b").read_text() == "two"
            assert not (root / "missing").exists() and not list((root / "out").iterdir())
