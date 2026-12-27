# SPDX-License-Identifier: Apache-2.0
"""Compare kill-after with GNU timeout using only short-lived children."""

import signal
import subprocess
import sys
import time


def check(args, status, stdout=b"", minimum=0):
    for cmd in (["/usr/bin/timeout"], [sys.argv[1], "timeout"]):
        # GNU timeout sends KILL to its own process group, including itself.
        start = time.monotonic()
        result = subprocess.run(
            [*cmd, *args], capture_output=True, timeout=5, start_new_session=True
        )
        assert time.monotonic() - start >= minimum, result
        code = result.returncode
        if code < 0:
            code = 128 - code
        assert (code, result.stdout, result.stderr) == (status, stdout, b""), result


# exec leaves a single process which ignores TERM and exits even if KILL never comes.
stubborn = ["/bin/sh", "-c", "trap '' TERM; exec /bin/sleep 2"]
check(["-k", "0.3", "0.3", *stubborn], 128 + signal.SIGKILL, minimum=0.55)
check(["--kill-after=0.0001", "--preserve-status", "--", "0.3", *stubborn],
      128 + signal.SIGKILL)

# A handler can finish during the grace period and preserve its exit status.
handler = """
import signal, sys, time
def finish(*args):
    time.sleep(0.1)
    sys.exit(37)
signal.signal(signal.SIGTERM, finish)
time.sleep(2)
"""
check(["--preserve-status", "-k1s", "0.5", sys.executable, "-c", handler], 37)
check(["--kill-after", "0", "0.2", "/bin/sh", "-c", "trap '' TERM; exec /bin/sleep 0.5"],
      124, minimum=0.45)
check(["-k", "0.1", "0", "printf", "%s", "--kill-after=bad"], 0, b"--kill-after=bad")

for flag in ("-k", "--kill-after"):
    invalid = subprocess.run(
        [sys.argv[1], "timeout", flag, "bad", "1", "printf", "started"],
        capture_output=True, timeout=5, start_new_session=True,
    )
    assert invalid.returncode == 125 and not invalid.stdout and b"bad" in invalid.stderr, invalid
