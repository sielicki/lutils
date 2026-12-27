# SPDX-License-Identifier: Apache-2.0
"""Check hostname's read-only display modes against Linux kernel values."""
import os
from pathlib import Path
import subprocess
import sys


def check(option, expected):
    result = subprocess.run([sys.argv[1], "hostname", option], capture_output=True,
                            text=True, timeout=15)
    assert result.returncode == 0, (option, result.returncode, result.stderr)
    assert result.stdout == expected, (option, result.stdout, expected)
    assert result.stderr == "", (option, result.stderr)


nis_domain = Path("/proc/sys/kernel/domainname").read_text()
for option in ("-y", "--yp", "--nis"):
    check(option, nis_domain)

short, _, suffix = os.uname().nodename.partition(".")
for option in ("-d", "--domain"):
    check(option, suffix + "\n")
for option in ("-s", "--short"):
    check(option, short + "\n")
