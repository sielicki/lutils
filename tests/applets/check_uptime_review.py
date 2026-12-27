# SPDX-License-Identifier: Apache-2.0
"""Compare both pretty uptime options with procps across minute boundaries."""
import subprocess
import sys


def output(*args):
    result = subprocess.run(args, capture_output=True, timeout=10)
    assert result.returncode == 0, (args, result.returncode, result.stderr)
    assert not result.stderr, (args, result.stderr)
    return result.stdout


for option in ("-p", "--pretty"):
    before = output("/usr/bin/uptime", option)
    actual = output(sys.argv[1], "uptime", option)
    after = output("/usr/bin/uptime", option)
    assert actual in (before, after), (option, actual, before, after)
