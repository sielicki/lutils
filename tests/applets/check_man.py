# SPDX-License-Identifier: Apache-2.0
"""Search fixture paths without running a formatter or pager."""
import os
from pathlib import Path
import subprocess
import sys
import tempfile


with tempfile.TemporaryDirectory() as root:
    for name in ["one/man1/demo.1", "one/cat1/demo.1", "one/man5/demo.5", "two/man1/demo.1.gz"]:
        path = Path(root, name)
        path.parent.mkdir(parents=True)
        path.touch()
    for args, expected in [
        (["-w", "demo"], "one/cat1/demo.1"),
        (["-aw", "demo"], "one/cat1/demo.1\none/man5/demo.5\ntwo/man1/demo.1.gz"),
        (["-w", "5", "demo"], "one/man5/demo.5"),
        (["-w", "demo.5"], "one/man5/demo.5"),
        (["-w", "-M", "two", "demo"], "two/man1/demo.1.gz"),
    ]:
        p = subprocess.run([sys.argv[1], "man", *args], cwd=root, capture_output=True,
                           env={**os.environ, "MANPATH": "one:two"}, timeout=5)
        assert (p.returncode, p.stdout, p.stderr) == (0, (expected + "\n").encode(), b""), p

    # A missing page must not prevent a later explicit path from being tried.
    p = subprocess.run([sys.argv[1], "man", "-w", "-Mone", "missing", "two/man1/demo.1"],
                       cwd=root, capture_output=True, timeout=5)
    assert (p.returncode, p.stdout, p.stderr) == (
        1, b"two/man1/demo.1.gz\n", b"man: no manual entry for 'missing'\n"), p
