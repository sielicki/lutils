# SPDX-License-Identifier: Apache-2.0
import re
import subprocess
import sys


def run(*args):
    return subprocess.run([sys.argv[1], "time", *args], capture_output=True, timeout=5)


result = run("-p", "sh", "-c", "sleep 0.1; printf child")
assert result.returncode == 0 and result.stdout == b"child", result
assert re.fullmatch(rb"real \d+\.\d\d\nuser \d+\.\d\d\nsys \d+\.\d\d\n", result.stderr), result
assert float(result.stderr.split()[1]) >= 0.08, result
result = run("true")
assert result.returncode == 0 and not result.stdout, result
assert re.fullmatch(rb"real\t0m \d+\.\d\ds\nuser\t0m \d+\.\d\ds\nsys\t0m \d+\.\d\ds\n", result.stderr)
result = run("-f", "%?", "echo", "unreachable")
assert result.returncode != 0 and not result.stdout and result.stderr, result
