# SPDX-License-Identifier: Apache-2.0
"""Compare decimal and binary kilo suffixes with GNU tools."""

from pathlib import Path
import subprocess
import sys
import tempfile


def check(data, *args, status=0):
    expected = subprocess.run(args, input=data, capture_output=True, timeout=5)
    actual = subprocess.run([sys.argv[1], *args], input=data, capture_output=True, timeout=5)
    assert expected.returncode == status, expected
    assert (actual.returncode, actual.stdout, actual.stderr) == (
        expected.returncode, expected.stdout, expected.stderr
    ), (expected, actual)


data = bytes(range(256)) * 9
for suffix in ("kB", "KB", "k", "K", "kiB", "KiB"):
    check(data, "head", "-c", "2" + suffix)
check(data, "head", "--bytes=-1kB")
check(b"row\n" * 1100, "head", "-n1kB")

# The shared multiplier also controls tail offsets and cmp limits.
check(data, "tail", "-c", "+1kB")
with tempfile.TemporaryDirectory() as directory:
    path = Path(directory) / "input"
    path.write_bytes(data)
    different = data[:1000] + b"!" + data[1001:]
    check(different, "cmp", "-s", "-n", "1kB", str(path), "-")
    check(different, "cmp", "-s", "-n", "1kiB", str(path), "-", status=1)
