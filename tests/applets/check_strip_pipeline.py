# SPDX-License-Identifier: Apache-2.0
"""Compare each stage of nixpkgs' inode-deduplicating strip pipeline."""

import subprocess
import sys


def run(cmd, args, data):
    return subprocess.run([*cmd, *args], input=data, capture_output=True,
                          check=True, timeout=5).stdout


data = b"3-4,bin/program\nname\0" b"3-4,bin/alias\0" b"1-2,lib/a, b.so\0"
for utility, flags in [("sort", ["-t,", "-k1,1", "-u", "-z"]),
                       ("cut", ["-d,", "-f2-", "-z"])]:
    expected = run([utility], flags, data)
    data = run([sys.argv[1], utility], flags, data)
    assert data == expected, (utility, expected, data)

assert data == b"lib/a, b.so\0bin/program\nname\0"
