# SPDX-License-Identifier: Apache-2.0
"""Check the documented shell word representation without evaluating user input."""

import shlex
import subprocess
import sys
import tempfile


with tempfile.TemporaryDirectory() as work:
    words = ["", "two words", "don't", "$HOME", "line\nbreak", r"a\b", "--help"]
    result = subprocess.run([sys.argv[1], "getopt", "-o", "a:", "--", "-a", words[2], "--", *words],
                            cwd=work, capture_output=True, text=True, timeout=5)
    assert result.returncode == 0 and not result.stderr, result
    assert shlex.split(result.stdout) == ["-a", words[2], "--", *words], result.stdout
