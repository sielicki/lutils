# SPDX-License-Identifier: Apache-2.0
"""Compare missing targets with util-linux as the unprivileged CI user."""

from pathlib import Path
import subprocess
import sys
import tempfile


def run(*args):
    result = subprocess.run(args, cwd=tmp, capture_output=True, timeout=5)
    return result.returncode, result.stdout, result.stderr


with tempfile.TemporaryDirectory() as tmp:
    for args in [
        ("missing-path",),
        (str(Path(tmp, "missing parent", "target")),),
        ("--", "--fake"),
        ("--fake", "missing-path"),
        ("missing-path", "--fake"),
    ]:
        expected = run("umount", *args)
        actual = run(sys.argv[1], "umount", *args)
        assert actual == expected, (args, actual, expected)
