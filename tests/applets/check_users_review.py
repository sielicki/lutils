# SPDX-License-Identifier: Apache-2.0
"""Compare users with GNU on space-padded Linux x86-64 utmpx names."""

from pathlib import Path
import subprocess
import sys
import tempfile


def run(*args):
    result = subprocess.run(args, capture_output=True, timeout=5)
    return result.returncode, result.stdout, result.stderr


with tempfile.TemporaryDirectory() as work:
    database = Path(work, "utmp")
    with database.open("wb") as stream:
        # Mix fixed-width and NUL-terminated names, including a repeated login.
        for name in (b"zed".ljust(32), b"alice  ", b"alice b  ", b"zed"):
            record = bytearray(384)
            record[0] = 7  # USER_PROCESS
            record[8:12] = b"tty1"
            record[44:44 + len(name)] = name
            stream.write(record)

    expected = run("users", database)
    assert expected == (0, b"alice alice b zed zed\n", b""), expected
    actual = run(sys.argv[1], "users", database)
    assert actual == expected, (actual, expected)
