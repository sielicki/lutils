# SPDX-License-Identifier: Apache-2.0
"""Check read-only sysctl lookups and argument validation on Linux."""
import subprocess
import sys


def check(*args, output="", code=0):
    result = subprocess.run([sys.argv[1], "sysctl", *args], capture_output=True,
                            text=True, timeout=10)
    assert result.returncode == code, (args, result.returncode, result.stderr)
    assert result.stdout == output, (args, result.stdout)
    assert bool(result.stderr) == bool(code), (args, result.stderr)


check("-N", "kernel.ostype", "kernel.osrelease", output="kernel.ostype\nkernel.osrelease\n")
check("--names", "kernel/ostype", output="kernel.ostype\n")
check("--names", "kernel.lutils_missing_key", code=1)
check("-N", "kernel..ostype", code=1)
check("-N", code=1)
check("-e", "kernel..ostype", code=1)
check("--ignore", "--", "-N", code=1)
check("--ignore", code=1)
