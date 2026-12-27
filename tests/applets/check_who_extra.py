# SPDX-License-Identifier: Apache-2.0
"""Check who count mode against a private Linux x86-64 utmpx database."""
from pathlib import Path
import struct
import subprocess
import sys
import tempfile


def check(*args, expected):
    result = subprocess.run([sys.argv[1], "who", *args], capture_output=True, timeout=5)
    assert (result.returncode, result.stdout, result.stderr) == (0, expected, b""), result


with tempfile.TemporaryDirectory() as tmp:
    database = Path(tmp, "utmp")
    database.touch()
    check("-q", database, expected=b"\n# users=0\n")

    # Preserve session order and repeated logins. Skip dead and unnamed entries.
    with database.open("wb") as stream:
        for kind, name in [(7, b"zed"), (8, b"gone"), (7, b""), (7, b"alice  "), (7, b"zed")]:
            record = bytearray(384)
            struct.pack_into("<h", record, 0, kind)
            struct.pack_into("32s", record, 44, name)
            stream.write(record)

    expected = b"zed alice zed\n# users=3\n"
    check("-q", database, expected=expected)
    check("--count", "--", database, expected=expected)
