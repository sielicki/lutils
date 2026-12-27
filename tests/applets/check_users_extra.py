# SPDX-License-Identifier: Apache-2.0
"""Check users option parsing with private, dash-prefixed login databases."""

from pathlib import Path
import subprocess
import sys
import tempfile


def run(*args):
    result = subprocess.run(args, cwd=work, capture_output=True, timeout=5)
    return result.returncode, result.stdout, result.stderr


with tempfile.TemporaryDirectory() as work:
    # Linux x86-64 utmpx USER_PROCESS with a nonempty login name.
    record = bytearray(384)
    record[0] = 7
    record[8:12] = b"tty1"
    record[44:49] = b"alice"
    for name in ("-x", "--invalid-option", "--help", "--", "-"):
        Path(work, name).write_bytes(record)
        assert run(sys.argv[1], "users", "--", name) == (0, b"alice\n", b""), name

    assert run(sys.argv[1], "users", "-") == (0, b"alice\n", b"")
    for option in ("-x", "--invalid-option"):
        expected = run("users", option)
        assert expected[0] == 1 and not expected[1] and expected[2], expected
        actual = run(sys.argv[1], "users", option)
        assert actual == expected, (option, actual, expected)
