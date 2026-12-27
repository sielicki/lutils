# SPDX-License-Identifier: Apache-2.0
"""Check the Linux signal listing without selecting any processes."""
import subprocess
import sys


expected = (
    "HUP INT QUIT ILL TRAP ABRT BUS FPE KILL USR1 SEGV USR2 PIPE ALRM TERM STKFLT\n"
    "CHLD CONT STOP TSTP TTIN TTOU URG XCPU XFSZ VTALRM PROF WINCH POLL PWR SYS\n"
)
for flag in ("-l", "--list"):
    result = subprocess.run(
        [sys.argv[1], "skill", flag], text=True, capture_output=True, timeout=5
    )
    assert result.returncode == 0, (flag, result.returncode, result.stderr)
    assert result.stdout == expected, (flag, result.stdout)
    assert result.stderr == "", (flag, result.stderr)
