# SPDX-License-Identifier: Apache-2.0
"""Compare renice diagnostics and priority reports using only safe targets."""
import os
import subprocess
import sys


def run(*args):
    result = subprocess.run(args, capture_output=True, timeout=5)
    return result.returncode, result.stdout, result.stderr


def compare(*args):
    expected = run("renice", *args)
    actual = run(sys.argv[1], "renice", *args)
    assert actual == expected, (args, actual, expected)


# Beyond the Linux PID limit but representable as a signed 32-bit PID.
missing = "999999999"
compare("-n", "1", "-p", missing)
compare("-n", "1")
compare("wrong", missing)
compare("1", "-p", "invalid")

with subprocess.Popen(["sleep", "60"]) as child:
    try:
        pid = str(child.pid)
        old = os.getpriority(os.PRIO_PROCESS, child.pid)
        level = str(min(old + 1, 19))

        # A malformed trailing operand must prevent even the first change.
        assert run(sys.argv[1], "renice", level, pid, "invalid") == run(
            "renice", level, "invalid"
        )
        assert os.getpriority(os.PRIO_PROCESS, child.pid) == old
        assert run(sys.argv[1], "renice", "+-0", pid)[0] == 1
        assert os.getpriority(os.PRIO_PROCESS, child.pid) == old

        compare("--priority", str(old), "--pid", pid)
        assert run(sys.argv[1], "renice", level, pid) == (
            0, f"{pid} (process ID) old priority {old}, new priority {level}\n".encode(), b""
        )
        assert os.getpriority(os.PRIO_PROCESS, child.pid) == int(level)
    finally:
        child.terminate()
