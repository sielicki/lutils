# SPDX-License-Identifier: Apache-2.0
"""Check GNU tsort tie breaking when several nodes are ready."""

import subprocess
import sys


for data in (
    b"z y\na b\nm m\n",            # Disconnected chains and an isolated node
    b"a b\na c\nb d\nc d\n",       # Successors and a shared dependency
    b"a b\na c\na b\nb b\n",       # Repeated edges and a self-pair
):
    reference = subprocess.run(
        ["tsort"], input=data, capture_output=True, timeout=10, check=True
    )
    actual = subprocess.run(
        [sys.argv[1], "tsort"], input=data, capture_output=True, timeout=10, check=True
    )
    if (actual.stdout, actual.stderr) != (reference.stdout, reference.stderr):
        raise AssertionError(f"{data!r}: expected {reference!r}, got {actual!r}")
