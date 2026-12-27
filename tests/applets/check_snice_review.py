# SPDX-License-Identifier: Apache-2.0
"""Check the uutils-procps signal listing without a process selector."""
import subprocess
import sys


expected = (
    b"HUP INT QUIT ILL TRAP ABRT BUS FPE KILL USR1 SEGV USR2 PIPE ALRM TERM STKFLT\n"
    b"CHLD CONT STOP TSTP TTIN TTOU URG XCPU XFSZ VTALRM PROF WINCH POLL PWR SYS\n"
)
for option in ("-l", "--list"):
    result = subprocess.run(
        [sys.argv[1], "snice", option], capture_output=True, timeout=5
    )
    assert (result.returncode, result.stdout, result.stderr) == (0, expected, b""), result
