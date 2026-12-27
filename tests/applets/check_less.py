# SPDX-License-Identifier: Apache-2.0
"""Do not silently send an entire file to an interactive terminal."""

import os
import select
import subprocess
import sys


master, slave = os.openpty()
try:
    result = subprocess.run([sys.argv[1], "less"], input=b"secret",
                            stdout=slave, stderr=subprocess.PIPE, timeout=5)
    assert result.returncode == 1 and b"interactive" in result.stderr, result
    assert not select.select([master], [], [], 0)[0]
finally:
    os.close(slave)
    os.close(master)
