# SPDX-License-Identifier: Apache-2.0
"""Compare file identity, ownership and timestamps with GNU test."""

import os
from pathlib import Path
import subprocess
import sys
import tempfile

binary = Path(sys.argv[1]).resolve()


def check(work, *args):
    def run(command):
        proc = subprocess.run([*command, *args], cwd=work, capture_output=True, timeout=10)
        return proc.returncode, proc.stdout, proc.stderr

    expected = run(["/usr/bin/test"])
    actual = run([binary, "test"])
    assert actual == expected, (args, actual, expected)


with tempfile.TemporaryDirectory() as work:
    # Keep the modification times in the same second to exercise subsecond comparisons.
    base = 1_700_000_000_000_000_000
    for name, offset in (("old", 0), ("new", 500_000_000), ("!", 500_000_000)):
        path = Path(work, name)
        path.touch()
        os.utime(path, ns=(base, base + offset))
    Path(work, "link").symlink_to("old")
    Path(work, "dangling").symlink_to("missing")
    Path(work, "root").symlink_to("/")

    # The root directory can have a different owner and group from our link.
    for op in ("-O", "-G"):
        for path in ("old", "link", "root", "dangling"):
            check(work, op, path)
    check(work, "!", "-ef", "!")

    for op in ("-nt", "-ot"):
        for left, right in (
            ("old", "new"), ("new", "old"), ("new", "!"), ("!", "old"),
            ("old", "missing"), ("missing", "old"), ("missing", "missing"),
            ("link", "new"), ("new", "dangling"),
        ):
            check(work, left, op, right)
        check(work, "!", "new", op, "old")
