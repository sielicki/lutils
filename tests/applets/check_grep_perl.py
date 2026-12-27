# SPDX-License-Identifier: Apache-2.0
"""The Perl-style subset rejects unsupported patterns and bounds backtracking."""

import subprocess
import sys


def reject(pattern, data=b"text\n"):
    proc = subprocess.run([sys.argv[1], "grep", "-P", pattern], input=data,
                          capture_output=True, timeout=10)
    assert proc.returncode == 2 and proc.stderr and not proc.stdout, (pattern, proc)


for pattern in [r"(?<=x+)text", r"(unclosed", r"(?i)text", r"\p{L}", r"(a?)*",
                r"a{2,5}", r"a+?", r"\1", "(" * 33 + "x" + ")" * 33, "x" * 4097]:
    reject(pattern)
reject("(a|aa)+x", b"a" * 35 + b"\n")
