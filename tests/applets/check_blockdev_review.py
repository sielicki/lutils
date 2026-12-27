# SPDX-License-Identifier: Apache-2.0
"""Compare read-only blockdev queries on disposable files with util-linux."""

from pathlib import Path
import subprocess
import sys
import tempfile


def compare(directory, *args):
    def run(*command):
        result = subprocess.run([*command, *args], cwd=directory,
                                capture_output=True, timeout=5)
        return result.returncode, result.stdout, result.stderr

    expected = run("blockdev")
    actual = run(sys.argv[1], "blockdev")
    assert actual == expected, (args, actual, expected)


with tempfile.TemporaryDirectory() as tmp:
    image = Path(tmp, "disk image")
    image.write_bytes(b"x" * 1535)
    compare(tmp)
    for query in ("--getsz", "--getsize64", "--getss", "--getro"):
        compare(tmp, query)
        compare(tmp, query, "missing-device")
        compare(tmp, query, image.name)
    compare(tmp, "--getsz", "--", "-missing")
    compare(tmp, "--getsz", image.name, "missing", image.name)
    compare(tmp, "--getsz", image.name + "/child")
    assert image.read_bytes() == b"x" * 1535
