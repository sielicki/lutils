# SPDX-License-Identifier: Apache-2.0
"""Check timeout status selection and forwarding of child arguments."""

import signal
import subprocess
import sys


def check(status, *args, stdout=b""):
    result = subprocess.run([sys.argv[1], "timeout", *args], capture_output=True, timeout=5)
    assert (result.returncode, result.stdout, result.stderr) == (status, stdout, b""), result


# The shell handles TERM and its background sleep must also release the pipes.
trapped = ["0.5", "/bin/sh", "-c", "trap 'exit 37' TERM; sleep 10 & wait"]
check(124, *trapped)
check(37, "--preserve-status", *trapped)
check(128 + signal.SIGTERM, "--preserve-status", "0.1", "sleep", "10")
check(23, "--preserve-status", "--", "1", "/bin/sh", "-c", "exit 23")
check(0, "0", "printf", "%s", "--preserve-status", stdout=b"--preserve-status")
