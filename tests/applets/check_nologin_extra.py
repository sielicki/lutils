# SPDX-License-Identifier: Apache-2.0
"""Check that nologin refuses access even when printing help or version."""

import subprocess
import sys


def run(*args):
    result = subprocess.run(
        [sys.argv[1], "nologin", *args], capture_output=True, timeout=10
    )
    assert result.returncode == 1 and result.stderr == b"", result
    return result.stdout


help_text = run("--help")
assert help_text.startswith(b"Usage: nologin ") and b"--command" in help_text
assert run("-h") == help_text
version = run("-V")
assert version.startswith(b"nologin (lutils) ")
assert run("--version") == version
assert run("-l", "-c", "ignored", "-h") == help_text

for option in ("--", "-c", "--command", "--init-file", "--rcfile"):
    assert run(option, "--help") == b"This account is currently not available.\n"
