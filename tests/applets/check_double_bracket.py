# SPDX-License-Identifier: Apache-2.0
import subprocess
import sys


result = subprocess.run([sys.argv[1], "[[", "yes", "]"], capture_output=True, timeout=10)
assert result.returncode == 2 and not result.stdout and b"missing ]]" in result.stderr, result
