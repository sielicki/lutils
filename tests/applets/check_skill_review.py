# SPDX-License-Identifier: Apache-2.0
"""Validate the operand of skill -p and its default signal."""
import signal
import subprocess
import sys


def skill(*args):
    return subprocess.run(
        [sys.argv[1], "skill", *args], capture_output=True, text=True, timeout=5
    )


# A PID operand must never be reinterpreted as a signal option.
for operand in ("-l", "-TERM", "--list"):
    result = skill("-p", operand)
    assert result.returncode == 1 and not result.stdout, result
    assert "expected a positive PID" in result.stderr, result

# Use signal zero for numeric limits so a regression cannot signal a group.
for operand in ("0", "-1", "2147483648"):
    result = skill("-0", "-p", operand)
    assert result.returncode == 1 and not result.stdout, result
    assert "PID" in result.stderr, result

with subprocess.Popen(["sleep", "60"]) as child:
    try:
        result = skill("-p", str(child.pid))
        assert result.returncode == 0 and not result.stdout and not result.stderr, result
        assert child.wait(timeout=5) == -signal.SIGTERM
    finally:
        if child.poll() is None:
            child.terminate()
