# SPDX-License-Identifier: Apache-2.0
"""Check both parsable CPU forms against util-linux on the same host."""
import subprocess
import sys


for option in ("--parse=CPU", "-p=CPU"):
    expected = subprocess.run(["lscpu", option], check=True, capture_output=True,
                              timeout=15)
    actual = subprocess.run([sys.argv[1], "lscpu", option], check=True,
                            capture_output=True, timeout=15)
    assert actual.stderr == expected.stderr, (option, actual.stderr, expected.stderr)
    assert actual.stdout == expected.stdout, (option, actual.stdout, expected.stdout)
